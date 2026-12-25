require 'open3'
require 'socket'
require 'open-uri'
require 'tempfile'
require 'uri'

module BackgroundRemoval
  class Error < StandardError; end

  # Downloads a remote image into a Tempfile. Only http(s) URLs are accepted.
  module Downloader
    ALLOWED_SCHEMES = %w[http https].freeze

    module_function

    # Returns [tempfile, base_name] where base_name is a filesystem-safe name
    # without extension, derived from the URL path.
    def fetch(url)
      uri = parse(url)
      download(uri)
    end

    def download(uri)
      # No extension from the URL: the format is sniffed from content, so a URL
      # cannot steer ImageMagick into a specific (possibly unsafe) coder.
      tempfile = Tempfile.new('background_removal', binmode: true)
      uri.open('rb') { |io| IO.copy_stream(io, tempfile) }
      tempfile.flush
      [tempfile, safe_basename(uri)]
    rescue OpenURI::HTTPError, SocketError, SystemCallError, Timeout::Error => e
      tempfile&.close!
      raise Error, "Could not download image: #{e.message}"
    end

    def parse(url)
      uri = URI.parse(url.to_s)
      unless ALLOWED_SCHEMES.include?(uri.scheme) && uri.host && !uri.host.empty?
        raise Error, "Image must be an http(s) URL, got: #{url.inspect}"
      end

      uri
    rescue URI::InvalidURIError
      raise Error, "Invalid image URL: #{url.inspect}"
    end

    def safe_basename(uri)
      name = File.basename(uri.path.to_s, '.*').gsub(/[^A-Za-z0-9_-]/, '_')
      name = name.sub(/\A[-_]+/, '')
      name.empty? ? "image-#{Time.now.to_i}" : name
    end
  end

  # Shared ImageMagick 7 helpers. Commands are run with an argument array,
  # never through a shell, so URLs and paths cannot inject commands.
  module ImageMagick
    FUZZ = '10%'.freeze

    module_function

    def run!(*args)
      stdout, stderr, status = Open3.capture3('magick', *args.map(&:to_s))
      raise Error, "ImageMagick failed: #{stderr.strip}" unless status.success?

      stdout
    rescue Errno::ENOENT
      raise Error, 'ImageMagick 7 (`magick` command) is required but was not found in PATH'
    end

    def dimensions(file)
      run!('identify', '-format', '%w %h', "#{file}[0]").split.map(&:to_i)
    end

    def output_path(dir, base_name)
      raise Error, 'Output path is required' if dir.nil? || dir.to_s.empty?
      raise Error, "Output directory does not exist: #{dir}" unless File.directory?(dir.to_s)

      File.join(dir.to_s, "#{base_name}.png")
    end
  end

  # Removes the background by flood-filling transparency from all four corners.
  class Processor
    attr_reader :output

    def initialize(img, path)
      raise Error, 'Please put image URL to processor(img, path)' if img.nil?

      tempfile, base_name = Downloader.fetch(img)
      begin
        @output = ImageMagick.output_path(path, base_name)
        width, height = ImageMagick.dimensions(tempfile.path)
        right = [width - 10, 0].max
        bottom = [height - 10, 0].max

        args = ["#{tempfile.path}[0]", '-alpha', 'set', '-fuzz', ImageMagick::FUZZ, '-fill', 'none']
        [[right, 10], [10, 10], [10, bottom], [right, bottom]].each do |x, y|
          args.push('-draw', "alpha #{x},#{y} floodfill")
        end
        ImageMagick.run!(*args, "png:#{@output}")
      ensure
        tempfile.close!
      end
    end
  end

  # Alternative mode: adds a 1px white border, flood-fills from it, then shaves it.
  class ProcessorWithFlag
    attr_reader :output

    def initialize(img, flag, path)
      raise Error, 'Please put image URL to processor(img, flag, path)' if img.nil?

      tempfile, base_name = Downloader.fetch(img)
      begin
        @output = ImageMagick.output_path(path, base_name)
        ImageMagick.run!("#{tempfile.path}[0]", '-bordercolor', 'white', '-border', '1x1',
                         '-alpha', 'set', '-fill', 'none', '-fuzz', ImageMagick::FUZZ,
                         '-draw', 'alpha 1,1 floodfill', '-shave', '1x1', "png:#{@output}")
      ensure
        tempfile.close!
      end
    end
  end
end

# Backward-compatible constant names from earlier versions.
module BackgroundRemover
  Processor = BackgroundRemoval::Processor
  Processor_with_flag = BackgroundRemoval::ProcessorWithFlag # rubocop:disable Naming/ClassAndModuleCamelCase
end
