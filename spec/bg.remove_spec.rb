require 'spec_helper'
require 'bg.remove'
require 'tmpdir'
require 'open3'

describe BgRemove do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  # Test helper: runs magick without the gem's policy/limits (for fixtures and checks).
  def raw_magick(*args)
    out, err, status = Open3.capture3('magick', *args.map(&:to_s))
    raise err unless status.success?

    out
  end

  # White 200x120 canvas with a red circle in the middle, in the given format.
  def fixture_image(format = 'jpg', size: '200x120')
    file = Tempfile.new('fixture', binmode: true)
    raw_magick('-size', size, 'xc:white', '-fill', 'red', '-draw', 'circle 100,60 100,20', "#{format}:#{file.path}")
    file
  end

  def stub_download(name = 'photo', file = fixture_image)
    allow(BgRemove::Downloader).to receive(:fetch).and_return([file, name])
  end

  def pixel_alpha(file, x, y)
    raw_magick(file, '-format', "%[fx:p{#{x},#{y}}.a]", 'info:').to_f
  end

  describe '.processor' do
    it 'removes the background and keeps the subject' do
      stub_download
      BgRemove.path = @dir
      result = BgRemove.processor('http://example.com/photo.jpg')

      expect(result.output).to eq(File.join(@dir, 'photo.png'))
      expect(pixel_alpha(result.output, 5, 5)).to eq(0.0)
      expect(pixel_alpha(result.output, 195, 115)).to eq(0.0)
      expect(pixel_alpha(result.output, 100, 60)).to eq(1.0)
    end

    it 'uses the flag processor when a flag is given' do
      stub_download
      BgRemove.path = @dir
      result = BgRemove.processor('http://example.com/photo.jpg', true)

      expect(result).to be_a(BgRemove::ProcessorWithFlag)
      expect(pixel_alpha(result.output, 5, 5)).to eq(0.0)
      expect(pixel_alpha(result.output, 100, 60)).to eq(1.0)
    end
  end

  describe 'input safety' do
    it 'rejects non-http(s) URLs' do
      ['file:///etc/passwd', '/etc/passwd', 'ftp://example.com/a.jpg', 'http://'].each do |url|
        expect { BgRemove::Downloader.parse(url) }.to raise_error(BgRemove::Error)
      end
    end

    it 'does not run shell metacharacters from the URL' do
      marker = File.join(@dir, 'pwned')
      url = "http://example.com/a.jpg;touch #{marker}"
      expect { BgRemove::Processor.new(url, @dir) }.to raise_error(BgRemove::Error)
      expect(File).not_to exist(marker)
    end

    it 'sanitizes the output file name' do
      uri = URI.parse('http://example.com/x/%24(touch%20y)%3B..%2Fevil.jpg')
      name = BgRemove::Downloader.safe_basename(uri)
      expect(name).to match(/\A[A-Za-z0-9_-]+\z/)
    end

    it 'raises when the output directory does not exist' do
      stub_download
      expect { BgRemove::Processor.new('http://example.com/a.jpg', File.join(@dir, 'nope')) }
        .to raise_error(BgRemove::Error, /does not exist/)
    end

    it 'raises when no image is given' do
      expect { BgRemove::Processor.new(nil, @dir) }.to raise_error(BgRemove::Error)
    end
  end

  describe 'ImageMagick hardening' do
    def file_with(content)
      file = Tempfile.new('payload', binmode: true)
      file.write(content)
      file.flush
      file
    end

    %w[png gif webp].each do |format|
      it "processes #{format.upcase} input" do
        stub_download('photo', fixture_image(format))
        result = BgRemove::Processor.new('http://example.com/photo', @dir)
        expect(pixel_alpha(result.output, 5, 5)).to eq(0.0)
        expect(pixel_alpha(result.output, 100, 60)).to eq(1.0)
      end
    end

    {
      'SVG' => '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"/>',
      'MVG' => "push graphic-context\nviewbox 0 0 10 10\npop graphic-context\n",
      'PostScript' => "%!PS\nshowpage\n",
      'plain text' => "hello\n"
    }.each do |label, content|
      it "rejects #{label} content even when the URL says .jpg" do
        stub_download('photo', file_with(content))
        expect { BgRemove::Processor.new('http://example.com/photo.jpg', @dir) }
          .to raise_error(BgRemove::Error, /Unsupported image format/)
        expect(Dir.children(@dir)).to be_empty
      end
    end

    it 'loads the bundled policy for its own commands' do
      expect(BgRemove::ImageMagick.env['MAGICK_CONFIGURE_PATH'].split(File::PATH_SEPARATOR).first)
        .to eq(BgRemove::ImageMagick::CONFIG_DIR)
      expect(File).to exist(File.join(BgRemove::ImageMagick::CONFIG_DIR, 'policy.xml'))
    end

    it 'denies dangerous coders through the policy even if detection were bypassed' do
      svg = file_with('<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"/>')
      out = File.join(@dir, 'x.png')
      %W[svg:#{svg.path} mvg:#{svg.path} text:/etc/hosts msl:#{svg.path} @/etc/hosts].each do |input|
        expect { BgRemove::ImageMagick.run!(input, "png:#{out}") }
          .to raise_error(BgRemove::Error, /not authorized|security policy|no decode delegate/i)
      end
      expect(File).not_to exist(out)
    end

    it 'enforces the size limit on huge images' do
      stub_download('wide', fixture_image('png', size: '20000x10'))
      expect { BgRemove::Processor.new('http://example.com/wide.png', @dir) }
        .to raise_error(BgRemove::Error, /exceeds (user )?limit/)
    end
  end
end
