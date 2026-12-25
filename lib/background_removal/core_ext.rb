module BackgroundRemoval
  @path = './'

  class << self
    attr_accessor :path
  end

  # Public entry point: BackgroundRemoval.processor(url) writes <name>.png into
  # BackgroundRemoval.path and returns the processor (see #output).
  def self.processor(img, flag = nil)
    if flag.nil?
      Processor.new(img, @path)
    else
      ProcessorWithFlag.new(img, flag, @path)
    end
  end
end
