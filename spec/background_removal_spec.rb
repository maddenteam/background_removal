require 'spec_helper'
require 'background_removal'
require 'tmpdir'

describe BackgroundRemoval do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  # White 200x120 canvas with a red circle in the middle.
  def fixture_image
    file = Tempfile.new('fixture', binmode: true)
    BackgroundRemoval::ImageMagick.run!('-size', '200x120', 'xc:white', '-fill', 'red',
                                        '-draw', 'circle 100,60 100,20', "jpg:#{file.path}")
    file
  end

  def stub_download(name = 'photo')
    allow(BackgroundRemoval::Downloader).to receive(:fetch).and_return([fixture_image, name])
  end

  def pixel_alpha(file, x, y)
    BackgroundRemoval::ImageMagick.run!(file, '-format', "%[fx:p{#{x},#{y}}.a]", 'info:').to_f
  end

  describe '.processor' do
    it 'removes the background and keeps the subject' do
      stub_download
      BackgroundRemoval.path = @dir
      result = BackgroundRemoval.processor('http://example.com/photo.jpg')

      expect(result.output).to eq(File.join(@dir, 'photo.png'))
      expect(pixel_alpha(result.output, 5, 5)).to eq(0.0)
      expect(pixel_alpha(result.output, 195, 115)).to eq(0.0)
      expect(pixel_alpha(result.output, 100, 60)).to eq(1.0)
    end

    it 'uses the flag processor when a flag is given' do
      stub_download
      BackgroundRemoval.path = @dir
      result = BackgroundRemoval.processor('http://example.com/photo.jpg', true)

      expect(result).to be_a(BackgroundRemoval::ProcessorWithFlag)
      expect(pixel_alpha(result.output, 5, 5)).to eq(0.0)
      expect(pixel_alpha(result.output, 100, 60)).to eq(1.0)
    end

    it 'keeps the old BackgroundRemover constant names' do
      expect(BackgroundRemover::Processor).to eq(BackgroundRemoval::Processor)
      expect(BackgroundRemover::Processor_with_flag).to eq(BackgroundRemoval::ProcessorWithFlag)
    end
  end

  describe 'input safety' do
    it 'rejects non-http(s) URLs' do
      ['file:///etc/passwd', '/etc/passwd', 'ftp://example.com/a.jpg', 'http://'].each do |url|
        expect { BackgroundRemoval::Downloader.parse(url) }.to raise_error(BackgroundRemoval::Error)
      end
    end

    it 'does not run shell metacharacters from the URL' do
      marker = File.join(@dir, 'pwned')
      url = "http://example.com/a.jpg;touch #{marker}"
      expect { BackgroundRemoval::Processor.new(url, @dir) }.to raise_error(BackgroundRemoval::Error)
      expect(File).not_to exist(marker)
    end

    it 'sanitizes the output file name' do
      uri = URI.parse('http://example.com/x/%24(touch%20y)%3B..%2Fevil.jpg')
      name = BackgroundRemoval::Downloader.safe_basename(uri)
      expect(name).to match(/\A[A-Za-z0-9_-]+\z/)
    end

    it 'raises when the output directory does not exist' do
      stub_download
      expect { BackgroundRemoval::Processor.new('http://example.com/a.jpg', File.join(@dir, 'nope')) }
        .to raise_error(BackgroundRemoval::Error, /does not exist/)
    end

    it 'raises when no image is given' do
      expect { BackgroundRemoval::Processor.new(nil, @dir) }.to raise_error(BackgroundRemoval::Error)
    end
  end
end
