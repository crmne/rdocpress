# frozen_string_literal: true

require "yaml"

module Rdocpress
  # Theme settings, read from .rdocpress.yml (or the file given with
  # --rdocpress-config) in the directory rdoc runs in.
  class Config
    FILE_NAMES = %w[.rdocpress.yml rdocpress.yml].freeze

    attr_reader :data

    def self.load(path = nil, base_dir: Dir.pwd)
      path ||= FILE_NAMES.map { |name| File.join(base_dir, name) }.find { |file| File.exist?(file) }
      data = path ? YAML.safe_load_file(path, aliases: true) || {} : {}
      raise ArgumentError, "#{path} must hold a mapping" unless data.is_a?(Hash)

      new(data)
    end

    def initialize(data = {})
      @data = stringify(data)
    end

    def [](key)
      @data[key.to_s]
    end

    def dig(*keys)
      keys.reduce(@data) { |value, key| value.is_a?(Hash) ? value[key.to_s] : nil }
    end

    def title(fallback)
      self["title"] || fallback
    end

    def nav
      Array(self["nav"])
    end

    def social_links
      links = Array(self["social_links"])
      repo = github_repository
      if links.empty? && repo
        links = [{ "icon" => "github", "link" => "https://github.com/#{repo}" }]
      end
      links
    end

    def github_repository
      self["github"] || dig("github_star", "repository")
    end

    def github_star?
      return false if self["github_star"] == false

      !github_repository.nil?
    end

    def edit_link_pattern
      pattern = dig("edit_link", "pattern")
      return pattern if pattern
      return nil if self["edit_link"] == false
      return nil unless github_repository

      "https://github.com/#{github_repository}/edit/#{self['branch'] || 'main'}/:path"
    end

    def source_link_pattern
      pattern = dig("source_link", "pattern")
      return pattern if pattern
      return nil unless github_repository

      "https://github.com/#{github_repository}/blob/#{self['branch'] || 'main'}/:path#L:line"
    end

    def light_syntax_theme
      dig("syntax", "light_theme") || "github"
    end

    def dark_syntax_theme
      dig("syntax", "dark_theme") || "github.dark"
    end

    def home
      self["home"].is_a?(Hash) ? self["home"] : nil
    end

    def sidebar
      self["sidebar"].is_a?(Hash) ? self["sidebar"] : {}
    end

    def labels
      self["labels"].is_a?(Hash) ? self["labels"] : {}
    end

    def label(key, fallback)
      labels[key.to_s] || fallback
    end

    def footer
      self["footer"].is_a?(Hash) ? self["footer"] : nil
    end

    def logo
      value = self["logo"]
      value = { "light" => value } if value.is_a?(String)
      value.is_a?(Hash) ? value : nil
    end

    def head_html
      self["head"].to_s
    end

    private

    def stringify(value)
      case value
      when Hash then value.to_h { |key, item| [key.to_s, stringify(item)] }
      when Array then value.map { |item| stringify(item) }
      else value
      end
    end
  end
end
