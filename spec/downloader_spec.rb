require 'spec_helper'
require 'background_removal'
require 'socket'
require 'open3'

describe BackgroundRemoval::Downloader do
  # Minimal HTTP server on 127.0.0.1 so specs need no network access.
  class TestServer
    attr_reader :port, :requests

    def initialize(routes)
      @routes = routes
      @requests = []
      @server = TCPServer.new('127.0.0.1', 0)
      @port = @server.addr[1]
      @thread = Thread.new { loop { handle(@server.accept) } }
    end

    def stop
      @thread.kill
      @server.close
    end

    private

    def handle(client)
      path = client.gets.to_s.split[1].to_s
      while (line = client.gets) && line != "\r\n"; end
      @requests << path
      status, headers, body = @routes.fetch(path, [404, {}, 'not found'])
      head = ["HTTP/1.1 #{status} X", 'Connection: close']
      headers.each { |k, v| head << "#{k}: #{v}" }
      client.write("#{head.join("\r\n")}\r\n\r\n#{body}")
    rescue IOError, SystemCallError
      nil
    ensure
      client&.close
    end
  end

  let(:image) { "\xFF\xD8\xFFfake-jpeg".b }
  let(:routes) do
    {
      '/img.jpg' => [200, { 'Content-Length' => image.bytesize }, image],
      '/redirect-ok' => [302, { 'Location' => '/img.jpg' }, ''],
      '/redirect-metadata' => [302, { 'Location' => 'http://169.254.169.254/latest/meta-data/' }, ''],
      '/redirect-file' => [302, { 'Location' => 'file:///etc/passwd' }, ''],
      '/redirect-redis' => [302, { 'Location' => 'http://93.184.215.14:6379/' }, ''],
      '/loop' => [302, { 'Location' => '/loop' }, ''],
      '/big' => [200, { 'Content-Length' => 100 }, 'x' * 100],
      '/big-no-length' => [200, {}, 'x' * 100]
    }
  end
  let!(:server) { TestServer.new(routes) }
  let(:base) { "http://127.0.0.1:#{server.port}" }

  around do |example|
    saved = %i[allowed_hosts allowed_ports allow_private_network max_download_bytes].to_h do |k|
      [k, BackgroundRemoval.public_send(k)]
    end
    example.run
  ensure
    saved.each { |k, v| BackgroundRemoval.public_send("#{k}=", v) }
  end

  after { server.stop }

  # The test server listens on a random high port; allow it, keep the defaults otherwise.
  before { BackgroundRemoval.allowed_ports = [80, 443, server.port] }

  # Treat the local test server as "public" so the real checks run for every other address.
  def allow_test_server
    allow(described_class).to receive(:blocked_ip?).and_wrap_original do |original, ip|
      ip.to_s == '127.0.0.1' ? false : original.call(ip)
    end
  end

  describe '.blocked_ip?' do
    blocked = %w[
      127.0.0.1 10.1.2.3 172.16.0.1 192.168.1.1 169.254.169.254 100.64.0.1 0.0.0.0
      224.0.0.1 255.255.255.255 ::1 :: ::ffff:127.0.0.1 ::ffff:169.254.169.254
      fd00::1 fe80::1 fe80::1%en0 64:ff9b::a9fe:a9fe not-an-ip
    ]
    blocked.each do |ip|
      it("blocks #{ip}") { expect(described_class.blocked_ip?(ip)).to be(true) }
    end

    %w[93.184.215.14 8.8.8.8 2606:4700:4700::1111].each do |ip|
      it("allows #{ip}") { expect(described_class.blocked_ip?(ip)).to be(false) }
    end
  end

  describe 'blocking internal targets' do
    %w[localhost 127.0.0.1 2130706433 [::1] 169.254.169.254].each do |host|
      it "rejects http://#{host}/" do
        expect { described_class.fetch("http://#{host}/img.jpg") }
          .to raise_error(BackgroundRemoval::Error, /non-public|resolve/)
      end
    end

    it 'does not even connect to a blocked host' do
      expect { described_class.fetch("#{base}/img.jpg") }.to raise_error(BackgroundRemoval::Error, /non-public/)
      expect(server.requests).to be_empty
    end

    it 'blocks a redirect to the cloud metadata address' do
      allow_test_server
      expect { described_class.fetch("#{base}/redirect-metadata") }
        .to raise_error(BackgroundRemoval::Error, /non-public/)
    end

    it 'blocks a redirect to a non-http scheme' do
      allow_test_server
      expect { described_class.fetch("#{base}/redirect-file") }
        .to raise_error(BackgroundRemoval::Error, /http\(s\)/)
    end

    it 'connects to the checked IP, not a re-resolved one (DNS rebinding)' do
      allow_test_server
      allow(described_class).to receive(:resolve).with('rebind.test').and_return(['127.0.0.1'])
      tempfile = described_class.download(URI("http://rebind.test:#{server.port}/img.jpg"))
      expect(File.binread(tempfile.path)).to eq(image)
    ensure
      tempfile&.close!
    end

    it 'ignores proxy environment variables' do
      allow_test_server
      old = ENV.fetch('http_proxy', nil)
      ENV['http_proxy'] = 'http://127.0.0.1:1'
      # A hostname (not 127.0.0.1) so Ruby would otherwise route it through the proxy.
      allow(described_class).to receive(:resolve).with('proxied.test').and_return(['127.0.0.1'])
      tempfile = described_class.download(URI("http://proxied.test:#{server.port}/img.jpg"))
      expect(File.binread(tempfile.path)).to eq(image)
    ensure
      old ? ENV['http_proxy'] = old : ENV.delete('http_proxy')
      tempfile&.close!
    end
  end

  describe 'allowed downloads' do
    before { allow_test_server }

    it 'downloads an image and follows a safe redirect' do
      tempfile, name = described_class.fetch("#{base}/redirect-ok")
      expect(File.binread(tempfile.path)).to eq(image)
      expect(name).to eq('redirect-ok')
    ensure
      tempfile&.close!
    end

    it 'stops after too many redirects' do
      expect { described_class.fetch("#{base}/loop") }.to raise_error(BackgroundRemoval::Error, /Too many redirects/)
    end

    it 'raises on HTTP errors' do
      expect { described_class.fetch("#{base}/missing") }.to raise_error(BackgroundRemoval::Error, /HTTP 404/)
    end

    it 'enforces the size limit from Content-Length' do
      BackgroundRemoval.max_download_bytes = 50
      expect { described_class.fetch("#{base}/big") }.to raise_error(BackgroundRemoval::Error, /larger than 50/)
    end

    it 'enforces the size limit while streaming' do
      BackgroundRemoval.max_download_bytes = 50
      expect { described_class.fetch("#{base}/big-no-length") }
        .to raise_error(BackgroundRemoval::Error, /larger than 50/)
    end
  end

  describe 'port restriction' do
    it 'defaults to ports 80 and 443' do
      lib = File.expand_path('../lib', __dir__)
      out, status = Open3.capture2(RbConfig.ruby, "-I#{lib}", '-rbackground_removal',
                                   '-e', 'print BackgroundRemoval.allowed_ports.inspect')
      expect(status).to be_success
      expect(out).to eq('[80, 443]')
    end

    it 'allows default ports for http and https URLs' do
      BackgroundRemoval.allowed_ports = [80, 443]
      %w[http://example.com/a.jpg https://example.com/a.jpg http://example.com:443/a.jpg].each do |url|
        expect { described_class.check_port!(URI(url)) }.not_to raise_error
      end
    end

    it 'rejects other ports before connecting' do
      BackgroundRemoval.allowed_ports = [80, 443]
      allow_test_server
      %w[22 6379 8080 9200].each do |port|
        expect { described_class.fetch("http://93.184.215.14:#{port}/a.jpg") }
          .to raise_error(BackgroundRemoval::Error, /Port is not allowed: #{port}/)
      end
      expect { described_class.fetch("#{base}/img.jpg") }.to raise_error(BackgroundRemoval::Error, /Port is not allowed/)
      expect(server.requests).to be_empty
    end

    it 'checks the port on redirects too' do
      allow_test_server
      expect { described_class.fetch("#{base}/redirect-redis") }
        .to raise_error(BackgroundRemoval::Error, /Port is not allowed: 6379/)
    end

    it 'accepts custom ports, and any port when set to nil' do
      allow_test_server
      BackgroundRemoval.allowed_ports = [server.port]
      tempfile, = described_class.fetch("#{base}/img.jpg")
      expect(File.binread(tempfile.path)).to eq(image)
      tempfile.close!

      BackgroundRemoval.allowed_ports = nil
      expect { described_class.check_port!(URI('http://example.com:6379/')) }.not_to raise_error
    end
  end

  describe 'configuration' do
    it 'allows private addresses only when allow_private_network is set' do
      BackgroundRemoval.allow_private_network = true
      tempfile, = described_class.fetch("#{base}/img.jpg")
      expect(File.binread(tempfile.path)).to eq(image)
    ensure
      tempfile&.close!
    end

    it 'enforces allowed_hosts' do
      BackgroundRemoval.allowed_hosts = ['images.example.com', '.cdn.example.com']
      check = ->(url) { described_class.check_host!(URI(url)) }
      expect { check.call('http://images.example.com/a.jpg') }.not_to raise_error
      expect { check.call('http://a.cdn.example.com/a.jpg') }.not_to raise_error
      expect { check.call('http://cdn.example.com/a.jpg') }.not_to raise_error
      expect { check.call('http://evil.com/a.jpg') }.to raise_error(BackgroundRemoval::Error, /not allowed/)
      expect { check.call('http://images.example.com.evil.com/a.jpg') }.to raise_error(BackgroundRemoval::Error)
      expect { check.call('http://evilcdn.example.com/a.jpg') }.to raise_error(BackgroundRemoval::Error)
    end
  end
end
