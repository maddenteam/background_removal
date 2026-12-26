# bg.remove

[![CI](https://github.com/arnon-innovation/bg.remove/actions/workflows/ruby.yml/badge.svg)](https://github.com/arnon-innovation/bg.remove/actions/workflows/ruby.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](MIT-LICENSE)

A Ruby gem that turns an image URL into a transparent PNG by removing its solid
background.

```ruby
require "bg.remove"

BgRemove.path = "/var/app/images"
BgRemove.processor("https://example.com/shirt.jpg").output
# => "/var/app/images/shirt.png"
```

- **Runs on your server.** It uses ImageMagick 7, with no API key and no
  third-party service.
- **Accepts untrusted URLs.** Downloads are protected against SSRF, and
  ImageMagick runs with a strict policy and resource limits.
- **Small.** No runtime gem dependencies. Works with or without Rails.

## Is it a good fit?

`bg.remove` works by color, not by recognizing the subject. It starts near the
edges of the image and clears every connected pixel within 10% of the
background color.

| Image | Result |
| --- | --- |
| Product photo, logo or artwork on one plain color | Works well |
| Background visible through a closed shape, such as a mug handle | The enclosed area stays opaque |
| Subject close to the background color, such as a white shirt on white | Parts of the subject may be removed |
| Scenery, gradients or a busy background | Not suitable; use a subject-detection tool |

## Installation

You need:

- Ruby 3.1 or later
- ImageMagick 7, with the `magick` command in `PATH` (ImageMagick 6 is not
  supported); check with `magick -version`

The gem is not on RubyGems yet, so install it from GitHub. Add this to your
`Gemfile` and run `bundle install`:

```ruby
gem "bg.remove",
    git: "https://github.com/arnon-innovation/bg.remove.git",
    tag: "v0.3.0"
```

## Usage

Set an output directory that already exists, then pass an `http` or `https`
image URL:

```ruby
BgRemove.path = "/var/app/images"

result = BgRemove.processor("https://example.com/shirt.jpg")
result.output # => "/var/app/images/shirt.png"
```

The call returns once the PNG is written. Input can be JPEG, PNG, GIF or WEBP;
only the first frame of an animation is used.

### Output file names

The name comes from the last part of the URL path. Characters other than
letters, digits, `-` and `_` become `_`, and a URL without a file name produces
`image-<timestamp>.png`.

**An existing file with the same name is overwritten.** If different URLs can
share a file name, use a separate output directory for each source, or move
each result before processing the next one.

### Choosing a mode

| | Default | Border mode |
| --- | --- | --- |
| Call | `BgRemove.processor(url)` | `BgRemove.processor(url, true)` |
| Starts from | Four points, 10 px in from each corner | The top-left pixel, plus a temporary white border |
| Use it when | All four corners show background | The subject touches a corner other than the top-left, on a white background |
| Avoid it when | The subject covers a corner; it will be removed | The subject covers the top-left corner, or the image has a frame |

Any second argument other than `nil` selects border mode, including `false`.

### Rails

Set the output directory in `config/initializers/bg_remove.rb`:

```ruby
BgRemove.path = Rails.root.join("tmp", "bg_remove").tap(&:mkpath).to_s
```

Each call downloads a file and runs ImageMagick, so use a background job rather
than a web request:

```ruby
class RemoveBackgroundJob < ApplicationJob
  def perform(url)
    result = BgRemove.processor(url)
    # Store or attach result.output here.
  rescue BgRemove::Error => e
    Rails.logger.warn("Background removal failed: #{e.message}")
  end
end
```

### Errors

Invalid or blocked URLs, failed downloads, unsupported formats, images over the
limits, a missing output directory and ImageMagick failures all raise
`BgRemove::Error`, with the reason in its message.

## Configuration

Settings are global and apply to every call.

| Setting | Default | Description |
| --- | --- | --- |
| `BgRemove.path` | `"./"` | Output directory. Must already exist. |
| `BgRemove.allowed_hosts` | `nil` | Hosts that images may come from. `nil` allows any public host. A leading dot also allows subdomains: `".example.com"`. |
| `BgRemove.allowed_ports` | `[80, 443]` | Ports that image URLs may use. `nil` allows any port and is not recommended. |
| `BgRemove.max_download_bytes` | `20 * 1024 * 1024` | Largest download, in bytes (20 MB). `nil` removes the limit. |
| `BgRemove.allow_private_network` | `false` | Allows loopback and private addresses. Use only in local development. |

If you know where your images come from, set `allowed_hosts`:

```ruby
BgRemove.allowed_hosts = ["images.example.com", ".cdn.example.com"]
```

## Security

### Downloads

- Only `http` and `https` URLs on allowed ports are fetched.
- Hosts that resolve to a loopback, private, link-local, cloud metadata or
  other reserved address are rejected, for both IPv4 and IPv6.
- Up to 3 redirects are followed, and every check runs again on each one.
- The connection goes to the exact IP address that was checked, which prevents
  DNS rebinding.
- Proxy environment variables are ignored.
- Connections time out after 5 seconds and reads after 10 seconds.

### ImageMagick

- The format is detected from the file contents, never from the URL.
- Commands run without a shell, so URLs and file names cannot inject commands.
- Each command is limited to 16,384 px per side, 256 MiB of memory, 512 MiB of
  memory map, 1 GiB of disk and 60 seconds.
- A [bundled policy](lib/bg.remove/imagemagick/policy.xml) blocks external
  programs, `@file` reads and every format the gem does not need.

### ImageMagick security policy

If your server's own ImageMagick policy explicitly allows a format, it can
override parts of the bundled one. For full protection, install the bundled
policy server-wide too.

This affects every program on the server that uses ImageMagick, so first check
that none of them need other formats. Then find the active policy file:

```bash
magick -list policy | grep Path
```

Back that file up, and replace it with the gem's copy. This prints the copy's
location:

```bash
echo "$(bundle show bg.remove)/lib/bg.remove/imagemagick/policy.xml"
```

## Development

With ImageMagick 7 installed:

```bash
bundle install
bundle exec rake
```

The specs use a local test server and need no internet access. CI runs them on
every push.

### Releasing

1. Update the version in `lib/bg.remove/version.rb`, run `bundle install` to
   update `Gemfile.lock`, and merge to `master`.
2. Tag the merge commit with the same version, such as `v0.4.0`, and push the
   tag.

The tag starts the [`Ruby Gem` workflow](.github/workflows/gempush.yml), which
publishes to RubyGems and needs the `RUBYGEMS_AUTH_TOKEN` repository secret. It
also publishes to GitHub Packages when `GPR_AUTH_TOKEN` is set.

## License

[MIT](MIT-LICENSE)
