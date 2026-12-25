# bg.remove

[![CI](https://github.com/maddenteam/bg.remove/actions/workflows/ruby.yml/badge.svg)](https://github.com/maddenteam/bg.remove/actions/workflows/ruby.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](MIT-LICENSE)

Remove solid image backgrounds and save the result as a transparent PNG.

`bg.remove` downloads an image from a URL, makes its background transparent with
[ImageMagick 7](https://imagemagick.org), and writes the result to a directory
you choose. It is built to accept URLs from untrusted users: downloads are
protected against SSRF, and ImageMagick runs with a format allowlist, a bundled
security policy and resource limits.

## Contents

- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Configuration](#configuration)
- [Error handling](#error-handling)
- [Security](#security)
- [Development](#development)
- [Releasing](#releasing)
- [License](#license)

## How it works

1. The image is downloaded over `http` or `https` into a temporary file.
2. Its real format is detected from the file contents. JPEG, PNG, GIF and WEBP
   are accepted.
3. ImageMagick flood-fills the background with transparency, starting from the
   image edges, with a 10% color tolerance.
4. The result is saved as `<name>.png`, where `<name>` comes from the URL path.

Because it uses flood fill, `bg.remove` works best on images with a **plain,
uniform background** such as product photos on white. It does not detect
subjects, so busy or photographic backgrounds will not be removed cleanly.

## Requirements

| Requirement | Version |
| --- | --- |
| Ruby | 3.1 or later |
| ImageMagick | 7.x, with the `magick` command in `PATH` |

ImageMagick 6 (`convert`) is not supported. Check your installation with:

```bash
magick -version
```

The gem has no runtime gem dependencies and works with or without Rails.

## Installation

Add the gem to your `Gemfile`:

```ruby
gem "bg.remove"
```

Then run:

```bash
bundle install
```

Or install it directly:

```bash
gem install bg.remove
```

## Usage

```ruby
require "bg.remove"

BgRemove.path = "/var/app/tmp/images"   # where PNG files are written

result = BgRemove.processor("https://example.com/images/shirt.jpg")
result.output # => "/var/app/tmp/images/shirt.png"
```

`BgRemove.processor` returns once the file is written. An existing file with
the same name is overwritten.

### Processing modes

| Call | Fills from | Suited to |
| --- | --- | --- |
| `BgRemove.processor(url)` | Four points, 10 px in from each corner | Uniform backgrounds of any color, including images with a thin frame or noisy edges |
| `BgRemove.processor(url, true)` | The top-left pixel, spreading through a 1 px white border added around the image | White or near-white backgrounds, including subjects that touch the corners |

### Rails

Configure the gem in an initializer, for example
`config/initializers/bg_remove.rb`:

```ruby
BgRemove.path = Rails.root.join("tmp", "bg_remove").tap(&:mkpath).to_s
```

Processing downloads a file and runs ImageMagick, so call it from a background
job rather than inside a web request.

## Configuration

All settings are module-level and apply to every call.

| Setting | Default | Description |
| --- | --- | --- |
| `BgRemove.path` | `"./"` | Output directory. It must already exist. |
| `BgRemove.allowed_hosts` | `nil` (any public host) | Host allowlist. A leading dot also allows subdomains, e.g. `".cdn.example.com"`. |
| `BgRemove.allowed_ports` | `[80, 443]` | Ports image URLs may use. `nil` allows any port (not recommended). |
| `BgRemove.max_download_bytes` | `20 * 1024 * 1024` (20 MB) | Maximum download size. `nil` disables the limit. |
| `BgRemove.allow_private_network` | `false` | Allow loopback and private addresses. Enable only for local development. |

Example:

```ruby
BgRemove.allowed_hosts = ["images.example.com", ".cdn.example.com"]
BgRemove.allowed_ports = [443]
BgRemove.max_download_bytes = 10 * 1024 * 1024
BgRemove.allow_private_network = Rails.env.development?
```

## Error handling

Every failure raises `BgRemove::Error` with a descriptive message, for example
an invalid or blocked URL, a download error or HTTP error status, an
unsupported image format, an image over the size limits, or ImageMagick being
unavailable.

```ruby
begin
  BgRemove.processor(url)
rescue BgRemove::Error => e
  Rails.logger.warn("Background removal failed: #{e.message}")
end
```

## Security

`bg.remove` assumes image URLs may come from untrusted users.

### Download protection (SSRF)

- Only `http` and `https` URLs on allowed ports (80 and 443 by default).
- Every address a host resolves to must be public. Loopback, private (RFC 1918),
  link-local (including the cloud metadata address `169.254.169.254`), CGNAT,
  multicast and reserved ranges are rejected for IPv4 and IPv6, including
  IPv4-mapped and NAT64 forms.
- Redirects are followed manually (at most 3), and the scheme, port and address
  are checked again on every hop.
- The connection is made to the IP address that was checked, so DNS rebinding
  cannot redirect it. TLS still verifies the original hostname.
- `http_proxy` and `https_proxy` environment variables are ignored.
- 5 second connect timeout, 10 second read timeout and a download size limit.

### ImageMagick hardening

- **Format allowlist.** The format is detected from the file's leading bytes,
  never from the URL. Only JPEG, PNG, GIF and WEBP are accepted, and
  ImageMagick is told which decoder to use. Only the first frame is read.
- **Bundled security policy.** `lib/bg.remove/imagemagick/policy.xml` is loaded
  through `MAGICK_CONFIGURE_PATH` for every command. It denies all delegates
  (such as Ghostscript and Inkscape), every coder except the allowed formats
  (so MVG, MSL, SVG, PS, TEXT and URL are blocked) and indirect `@file` reads.
- **Resource limits** on every command: 16,384 px width and height,
  128 megapixels, 256 MiB memory, 512 MiB memory map, 1 GiB disk and
  60 seconds.
- Commands run without a shell, with each argument passed separately, so URLs
  and file names cannot inject commands.

### Installing the policy server-wide

A system ImageMagick policy that explicitly *allows* a coder can override parts
of the bundled policy. The format allowlist and resource limits still apply,
but for complete protection install the policy server-wide as well:

```bash
# Find the configuration directory ImageMagick uses, e.g. /etc/ImageMagick-7/
magick -list policy | grep Path

sudo cp "$(gem contents bg.remove | grep imagemagick/policy.xml)" /etc/ImageMagick-7/policy.xml
```

A server-wide policy affects every program on that server that uses
ImageMagick. Check that they only need JPEG, PNG, GIF and WEBP before
installing it.

## Development

Install ImageMagick 7 and the development dependencies, then run the test
suite:

```bash
bundle install
bundle exec rake
```

The specs start a small HTTP server inside the test process and need no
internet access. Continuous integration runs on every push using a pinned,
checksum-verified ImageMagick build (see `.github/workflows/ruby.yml`).

## Releasing

1. Update `BgRemove::VERSION` in `lib/bg.remove/version.rb` and merge it into
   `master`.
2. Tag the merge commit and push the tag:

   ```bash
   git tag -a v0.3.0 -m "v0.3.0"
   git push origin v0.3.0
   ```

The `Ruby Gem` workflow checks that the tag matches `BgRemove::VERSION`, then
publishes to GitHub Packages and RubyGems. It needs the `GPR_AUTH_TOKEN` and
`RUBYGEMS_AUTH_TOKEN` repository secrets.

## License

Released under the [MIT License](MIT-LICENSE).
