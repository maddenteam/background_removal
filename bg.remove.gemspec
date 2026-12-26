$LOAD_PATH.push File.expand_path('lib', __dir__)

# Maintain your gem's version:
require 'bg.remove/version'

# Describe your gem and declare its dependencies:
Gem::Specification.new do |s|
  s.name        = 'bg.remove'
  s.version     = BgRemove::VERSION
  s.authors     = ['Arnon Hongklay']
  s.email       = ['arnon@hongklay.com']
  s.homepage    = 'https://github.com/arnon-innovation/bg.remove'
  s.summary     = 'Turn an image URL into a transparent PNG by removing its solid background.'
  s.description = <<~DESC
    bg.remove downloads an image from a URL, removes its solid background with
    ImageMagick 7 and saves the result as a transparent PNG. It suits product
    photos, logos and artwork on a plain color. It runs on your own server with
    no API key, and is built for untrusted URLs, with SSRF protection, a strict
    ImageMagick policy and resource limits.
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
