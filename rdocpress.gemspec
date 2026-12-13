# frozen_string_literal: true

require_relative "lib/rdocpress/version"

Gem::Specification.new do |spec|
  spec.name = "rdocpress"
  spec.version = Rdocpress::VERSION
  spec.authors = ["Carmine Paolino"]
  spec.summary = "VitePress for Ruby: beautiful documentation sites from RDoc"
  spec.description = "An RDoc generator that builds a gem's Markdown guides and API into one " \
                     "VitePress-style site, with search, dark mode, versions, llms.txt and code " \
                     "examples linked to the API they use. No Node.js."
  spec.homepage = "https://rdocpress.dev"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"
  spec.metadata = {
    "documentation_uri" => "https://rdocpress.dev",
    "source_code_uri" => "https://github.com/crmne/rdocpress",
    "changelog_uri" => "https://github.com/crmne/rdocpress/releases",
    "bug_tracker_uri" => "https://github.com/crmne/rdocpress/issues",
    "funding_uri" => "https://github.com/sponsors/crmne",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*", "exe/*", "LICENSE", "README.md"]
  spec.bindir = "exe"
  spec.executables = ["rdocpress"]
  spec.require_paths = ["lib"]

  spec.add_dependency "nokogiri", ">= 1.15"
  spec.add_dependency "prism", ">= 1.0"
  spec.add_dependency "rdoc", ">= 7.0"
  spec.add_dependency "rouge", ">= 4.0"
  spec.add_dependency "webrick", ">= 1.8"
end
