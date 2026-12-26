# Security Policy

## Supported versions

Security fixes are released for the latest version only.

| Version | Supported |
| --- | --- |
| 0.3.x | Yes |
| Earlier than 0.3 | No |

## Reporting a vulnerability

**Please do not open a public issue or pull request for a security problem.**

Report it privately through GitHub:
[Report a vulnerability](https://github.com/arnon-innovation/bg.remove/security/advisories/new).
Only you and the maintainers can see the report. You need a GitHub account.

Please include:

- The `bg.remove`, Ruby and ImageMagick versions you used
- Your `BgRemove` settings, if you changed any defaults
- Steps to reproduce, with a sample URL or image if possible
- What an attacker could do with it

We will reply in the report, work on a fix with you there, and publish an
advisory once a fixed version is available. Tell us if you would like to be
credited.

## Scope

Examples of what to report:

- Reaching a private or reserved address, or a host or port that the settings
  do not allow
- Running commands, or reading or writing files outside the output directory,
  through an image URL or image content
- Getting past the image format check, the bundled ImageMagick policy or the
  resource limits

Usually not a vulnerability in this gem:

- Problems that need a protection to be turned off, such as
  `allow_private_network = true` or `allowed_ports = nil`
- A server's own ImageMagick policy overriding the bundled one, which is
  covered in the [README](README.md#imagemagick-security-policy)
- Vulnerabilities in ImageMagick itself; report those to the
  [ImageMagick project](https://github.com/ImageMagick/ImageMagick/security/policy)
