require 'ipaddr'
require 'net/http'
require 'socket'
require 'tempfile'
require 'uri'

module BackgroundRemoval
  class Error < StandardError; end

  # Downloads a remote image into a Tempfile with SSRF protection:
  # - only http(s) URLs on BackgroundRemoval.allowed_ports (default 80/443),
  #   optionally restricted to BackgroundRemoval.allowed_hosts
  # - every resolved address must be public (no loopback, private, link-local,
  #   cloud metadata, multicast or reserved ranges), checked on every redirect
  # - the connection is pinned to the checked IP, so DNS rebinding cannot swap it
  # - environment proxies are ignored, so the proxy cannot reach internal hosts
  # - timeouts, a redirect limit and a size limit (BackgroundRemoval.max_download_bytes)
  module Downloader
    ALLOWED_SCHEMES = %w[http https].freeze
    MAX_REDIRECTS = 3
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 10

    BLOCKED_RANGES = %w[
      0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12
      192.0.0.0/24 192.0.2.0/24 192.88.99.0/24 192.168.0.0/16 198.18.0.0/15
      198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
      ::/96 ::ffff:0:0/96 64:ff9b::/96 64:ff9b:1::/48 100::/64 2001::/32
      2001:db8::/32 2002::/16 fc00::/7 fe80::/10 fec0::/10 ff00::/8
    ].map { |range| IPAddr.new(range) }.freeze

    module_function

    # Returns [tempfile, base_name] where base_name is a filesystem-safe name
    # without extension, derived from the original URL path.
    def fetch(url)
      uri = parse(url)
      [download(uri), safe_basename(uri)]
    end

    def parse(url)
      uri = URI.parse(url.to_s)
      unless ALLOWED_SCHEMES.include?(uri.scheme) && uri.hostname && !uri.hostname.empty?
        raise Error, "Image must be an http(s) URL, got: #{url.inspect}"
      end

      uri
    rescue URI::InvalidURIError
      raise Error, "Invalid image URL: #{url.inspect}"
    end

    def download(uri)
      # No extension from the URL: the format is sniffed from content, so a URL
      # cannot steer ImageMagick into a specific (possibly unsafe) coder.
      tempfile = Tempfile.new('background_removal', binmode: true)
      current = uri
      (MAX_REDIRECTS + 1).times do
        current = request(current, tempfile)
        return tempfile if current.nil?
      end
      raise Error, "Too many redirects (max #{MAX_REDIRECTS})"
    rescue StandardError => e
      tempfile&.close!
      raise e if e.is_a?(Error)

      raise Error, "Could not download image: #{e.message}"
    end

    # Performs one GET. Returns nil when the body was saved, or the next URI on redirect.
    def request(uri, tempfile)
      check_host!(uri)
      check_port!(uri)
      ip = safe_address!(uri.hostname)

      http = Net::HTTP.new(uri.hostname, uri.port, nil) # nil: ignore *_proxy env vars
      http.ipaddr = ip
      http.use_ssl = uri.scheme == 'https'
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT

      http.start do |conn|
        conn.request(Net::HTTP::Get.new(uri)) do |res|
          case res
          when Net::HTTPSuccess
            save_body(res, tempfile)
            return nil
          when Net::HTTPRedirection
            location = res['location'] or raise Error, 'Redirect without Location header'
            return parse(uri.merge(location).to_s)
          else
            raise Error, "Could not download image: HTTP #{res.code}"
          end
        end
      end
    end

    def save_body(res, tempfile)
      limit = BackgroundRemoval.max_download_bytes
      raise Error, "Image is larger than #{limit} bytes" if limit && res['content-length'].to_i > limit

      size = 0
      res.read_body do |chunk|
        size += chunk.bytesize
        raise Error, "Image is larger than #{limit} bytes" if limit && size > limit

        tempfile.write(chunk)
      end
      tempfile.flush
    end

    def check_port!(uri)
      allowed = Array(BackgroundRemoval.allowed_ports).map(&:to_i)
      return if allowed.empty? || allowed.include?(uri.port)

      raise Error, "Port is not allowed: #{uri.port} (allowed: #{allowed.join(', ')})"
    end

    def check_host!(uri)
      allowed = Array(BackgroundRemoval.allowed_hosts).map { |h| h.to_s.downcase }
      return if allowed.empty?

      host = uri.hostname.downcase
      ok = allowed.any? { |h| h.start_with?('.') ? host.end_with?(h) || host == h[1..] : host == h }
      raise Error, "Host is not allowed: #{host}" unless ok
    end

    # Resolves the host and returns one IP to connect to. Raises if any
    # resolved address is non-public (unless allow_private_network is set).
    def safe_address!(host)
      addresses = resolve(host)
      raise Error, "Could not resolve host: #{host}" if addresses.empty?

      unless BackgroundRemoval.allow_private_network
        blocked = addresses.find { |ip| blocked_ip?(ip) }
        raise Error, "Host resolves to a non-public address: #{host}" if blocked
      end

      addresses.first
    end

    def resolve(host)
      Addrinfo.getaddrinfo(host, nil, nil, :STREAM).map(&:ip_address).uniq
    rescue SocketError
      []
    end

    def blocked_ip?(ip)
      addr = IPAddr.new(ip.to_s.sub(/%.*\z/, '')) # drop IPv6 zone id
      addr = addr.native if addr.ipv6? && addr.ipv4_mapped?
      BLOCKED_RANGES.any? { |range| range.family == addr.family && range.include?(addr) }
    rescue IPAddr::InvalidAddressError
      true
    end

    def safe_basename(uri)
      name = File.basename(uri.path.to_s, '.*').gsub(/[^A-Za-z0-9_-]/, '_')
      name = name.sub(/\A[-_]+/, '')
      name.empty? ? "image-#{Time.now.to_i}" : name
    end
  end
end
