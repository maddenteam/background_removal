require 'open3'
require 'background_removal/downloader'

module BackgroundRemoval
  # Shared ImageMagick 7 helpers. Commands are run with an argument array,
  # never through a shell, so URLs and paths cannot inject commands.
  module ImageMagick
    FUZZ = '10%'.freeze

    # Directory holding the gem's policy.xml (see that file for details).
    CONFIG_DIR = File.expand_path('imagemagick', __dir__).freeze

    # Resource limits passed on every command. Command-line limits can only
    # lower what the system policy allows, so they apply on any server.
    LIMITS = %w[
      -limit width 16KP -limit height 16KP -limit area 128MP
      -limit memory 256MiB -limit map 512MiB -limit disk 1GiB -limit time 60
    ].freeze

    # Accepted input formats, detected from the file's leading bytes (never
    # from the URL), mapped to the ImageMagick coder used to read them.
    def self.format_of(header)
      header = header.b
      if header.start_with?("\xFF\xD8\xFF".b) then 'jpeg'
      elsif header.start_with?("\x89PNG\r\n\x1A\n".b) then 'png'
      elsif header.start_with?('GIF87a', 'GIF89a') then 'gif'
      elsif header.start_with?('RIFF') && header[8, 4] == 'WEBP' then 'webp'
      end
    end

    module_function

    def run!(*args)
      args = args.map(&:to_s)
      # `magick identify` takes its settings after the subcommand.
      cmd = args.first == 'identify' ? ['identify', *LIMITS, *args.drop(1)] : [*LIMITS, *args]
      stdout, stderr, status = Open3.capture3(env, 'magick', *cmd)
      raise Error, "ImageMagick failed: #{stderr.strip}" unless status.success?

      stdout
    rescue Errno::ENOENT
      raise Error, 'ImageMagick 7 (`magick` command) is required but was not found in PATH'
    end

    def env
      existing = ENV.fetch('MAGICK_CONFIGURE_PATH', nil)
      { 'MAGICK_CONFIGURE_PATH' => [CONFIG_DIR, existing].compact.join(File::PATH_SEPARATOR) }
    end

    # Returns "<coder>:<path>[0]" so ImageMagick reads the file with exactly
    # the detected coder (first frame only). Raises for any other format.
    def input_for(file)
      format = format_of(File.binread(file, 12).to_s)
      raise Error, 'Unsupported image format (allowed: JPEG, PNG, GIF, WEBP)' unless format

      "#{format}:#{file}[0]"
    end

    def dimensions(input)
      run!('identify', '-format', '%w %h', input).split.map(&:to_i)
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
        input = ImageMagick.input_for(tempfile.path)
        width, height = ImageMagick.dimensions(input)
        right = [width - 10, 0].max
        bottom = [height - 10, 0].max

        args = [input, '-alpha', 'set', '-fuzz', ImageMagick::FUZZ, '-fill', 'none']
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
        ImageMagick.run!(ImageMagick.input_for(tempfile.path), '-bordercolor', 'white', '-border', '1x1',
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
