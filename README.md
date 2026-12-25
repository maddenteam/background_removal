# Background Removal
Short description and motivation.

## Usage
How to use my plugin.

## Requirements
- Ruby >= 3.1
- ImageMagick 7 (the `magick` command must be in `PATH`)
- Image URLs must be `http` or `https`

## Installation
Add this line to your application's Gemfile:

```ruby
gem 'background_removal'
```

And then execute:
```bash
$ bundle
```

Or install it yourself as:
```bash
$ gem install background_removal
```

## Contributing
Contribution directions go here.

## License
The gem is available as open source under the terms of the [MIT License](http://opensource.org/licenses/MIT).

## How to Configure

at config/initializers/background_removal.rb

```
BackgroundRemoval.path = Rails.root.join("tmp")
```

### Download safety (SSRF protection)

Image URLs are downloaded with these protections on by default:

- Only `http`/`https` URLs on ports 80 and 443 (configurable). Hosts that resolve to loopback, private, link-local
  (including cloud metadata `169.254.169.254`), multicast or reserved addresses
  are rejected. Scheme, port and address are checked on the first request and
  on every redirect (max 3).
- The connection goes to the IP address that was checked (no DNS rebinding),
  and `http_proxy`/`https_proxy` environment variables are ignored.
- Timeouts (5s connect, 10s read) and a size limit.

Optional settings:

```ruby
# Only allow these hosts (a leading dot also allows subdomains). Default: any public host.
BackgroundRemoval.allowed_hosts = ["images.example.com", ".cdn.example.com"]

# Ports image URLs may use. Default: [80, 443]. nil allows any port (not recommended).
BackgroundRemoval.allowed_ports = [80, 443, 8443]

# Maximum image size in bytes (nil = no limit). Default: 20 MB.
BackgroundRemoval.max_download_bytes = 10 * 1024 * 1024

# Allow private/loopback addresses. Only for local development. Default: false.
BackgroundRemoval.allow_private_network = Rails.env.development?
```

Failures raise `BackgroundRemoval::Error`.

### ImageMagick security policy

The gem hardens every ImageMagick call it makes:

- **Format allowlist:** the downloaded file's real format is detected from its
  bytes (not the URL). Only JPEG, PNG, GIF and WEBP are accepted, and
  ImageMagick is told exactly which decoder to use (first frame only).
- **Bundled policy:** `lib/background_removal/imagemagick/policy.xml` is loaded
  through `MAGICK_CONFIGURE_PATH`. It denies all delegates (Ghostscript,
  Inkscape, ...), all coders except the ones above (so MVG, MSL, SVG, PS, TEXT,
  URL, ... are blocked) and indirect `@file` reads.
- **Resource limits:** width/height 16K px, 128 megapixels, 256 MiB memory,
  1 GiB disk, 60 s per command.

A system policy that explicitly *allows* a coder can override parts of the
bundled one. For full protection, also install it server-wide:

```bash
# Find the config directory ImageMagick uses (e.g. /etc/ImageMagick-7/)
magick -list policy | grep Path
sudo cp "$(bundle exec gem contents background_removal | grep imagemagick/policy.xml)" /etc/ImageMagick-7/policy.xml
```

Note that a server-wide policy affects every program on that server that uses
ImageMagick; check that they only need the formats listed above.

## Test

```
result = BackgroundRemoval.processor("http://www.trollheaven.com/wp-content/uploads/2015/02/esq-00-women-pp.jpg")
result.output # => "<BackgroundRemoval.path>/esq-00-women-pp.png"
```

### Original

![http://www.trollheaven.com/wp-content/uploads/2015/02/esq-00-women-pp.jpg](http://www.trollheaven.com/wp-content/uploads/2015/02/esq-00-women-pp.jpg)

### Finalize

![esq-00-women-pp](https://cloud.githubusercontent.com/assets/2420363/10118363/4bc42840-64a0-11e5-8d46-4e760e34950c.png)
