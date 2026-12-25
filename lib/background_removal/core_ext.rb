module BackgroundRemoval
  @path = './'
  @allowed_hosts = nil
  @allowed_ports = [80, 443]
  @allow_private_network = false
  @max_download_bytes = 20 * 1024 * 1024

  class << self
    # Directory where the resulting PNG is written.
    attr_accessor :path

    # Optional host allowlist, e.g. ['images.example.com', '.cdn.example.com']
    # (a leading dot also allows subdomains). nil or [] allows any public host.
    attr_accessor :allowed_hosts

    # Ports image URLs may use, checked on every redirect. Default [80, 443].
    # nil or [] allows any port (not recommended).
    attr_accessor :allowed_ports

    # Allow downloads from loopback/private/link-local addresses. Keep false in
    # production; only enable for local development against internal servers.
    attr_accessor :allow_private_network

    # Maximum image size in bytes (nil disables the limit). Default 20 MB.
    attr_accessor :max_download_bytes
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
