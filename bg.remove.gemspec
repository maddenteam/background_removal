$LOAD_PATH.push File.expand_path('lib', __dir__)

# Maintain your gem's version:
require 'bg.remove/version'

# Describe your gem and declare its dependencies:
Gem::Specification.new do |s|
  s.name        = 'bg.remove'
  s.version     = BgRemove::VERSION
  s.authors     = ['Arnon Hongklay']
  s.email       = ['arnon@hongklay.com']
  s.homepage    = 'https://github.com/maddenteam/bg.remove'
  s.summary     = 'Remove solid image backgrounds and save the result as a transparent PNG.'
  s.description = <<~DESC
    bg.remove downloads an image from a URL and makes its solid background
    transparent with ImageMagick 7, saving the result as a PNG. Downloads are
    protected against SSRF and ImageMagick runs with a format allowlist, a
    bundled security policy and resource limits.
  DESC
  s.license = 'MIT'
  s.metadata = {
    'source_code_uri' => s.homepage,
    'bug_tracker_uri' => "#{s.homepage}/issues"
  }

  s.files             = `git ls-files`.split("\n")
  s.test_files        = `git ls-files -- {test,spec,features}/*`.split("\n")
  s.executables       = `git ls-files -- bin/*`.split("\n").map { |f| File.basename(f) }
  # s.files = Dir["{app,config,db,lib}/**/*", "MIT-LICENSE", "Rakefile", "README.rdoc"]
  s.require_paths     = ['lib']

  s.required_ruby_version = '>= 3.1'

  s.add_development_dependency 'rake', '~> 13.0'
  s.add_development_dependency 'rdoc', '~> 6.0'
  s.add_development_dependency 'rspec', '~> 3.13'
end
