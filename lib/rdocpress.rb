# frozen_string_literal: true

require "rdoc"
require_relative "rdocpress/version"

# VitePress for Ruby: an RDoc generator that builds a project's Markdown guides
# and API reference into one documentation site.
module Rdocpress
  ROOT = File.expand_path("rdocpress", __dir__)

  autoload :Config, "rdocpress/config"
  autoload :Highlighter, "rdocpress/highlighter"
  autoload :CodeLinker, "rdocpress/code_linker"
  autoload :HtmlFilter, "rdocpress/html_filter"
  autoload :Paths, "rdocpress/paths"
  autoload :SEO, "rdocpress/seo"
  autoload :SocialCards, "rdocpress/social_cards"
  autoload :View, "rdocpress/view"
end

require_relative "rdocpress/generator"
require_relative "rdocpress/erb_pages"
