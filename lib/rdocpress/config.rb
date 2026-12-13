# frozen_string_literal: true

require "date"
require "yaml"

module Rdocpress
  # Theme settings, read from .rdocpress.yml (or the file given with
  # <tt>--rdocpress-config</tt>) in the directory rdoc runs in.
  #
  # The settings are Jekyll VitePress's, in the same shapes: the site keys of
  # _config.yml (title, description, url, baseurl, lang, author, ...) and the
  # keys under its jekyll_vitepress: block sit at the top level, and its data
  # files become keys named after them (navigation, sidebar, social_links,
  # versions). Per-page settings, front matter in Jekyll, go under pages:,
  # keyed by the page's file.
  class Config
    FILE_NAMES = %w[.rdocpress.yml rdocpress.yml].freeze

    attr_reader :data, :base_dir

    # Reads the settings at +path+, or the first of FILE_NAMES in +base_dir+.
    #: (?String? path, ?base_dir: String) -> Config
    def self.load(path = nil, base_dir: Dir.pwd)
      path ||= FILE_NAMES.map { |name| File.join(base_dir, name) }.find { |file| File.exist?(file) }
      data = path ? YAML.safe_load_file(path, aliases: true, permitted_classes: [Date, Time]) || {} : {}
      raise ArgumentError, "#{path} must hold a mapping" unless data.is_a?(Hash)

      # A jekyll_vitepress: block, as pasted from _config.yml, counts as top
      # level.
      theme = data.delete("jekyll_vitepress")
      data = theme.merge(data) if theme.is_a?(Hash)
      new(data, base_dir: base_dir)
    end

    def initialize(data = {}, base_dir: Dir.pwd)
      @data = stringify(data)
      @base_dir = base_dir
    end

    def [](key)
      @data[key.to_s]
    end

    def dig(*keys)
      keys.reduce(@data) { |value, key| value.is_a?(Hash) ? value[key.to_s] : nil }
    end

    # A setting group such as footer or edit_link: its hash, or {} when it is
    # unset or false.
    def section(key)
      value = self[key]
      value.is_a?(Hash) ? value : {}
    end

    # Whether a feature group is on: false or enabled: false turns it off.
    # +default+ is used when the group is not set at all.
    def enabled?(key, default: true)
      value = self[key]
      return default if value.nil?
      return value if value == true || value == false

      value.is_a?(Hash) ? value["enabled"] != false : default
    end

    def title(fallback)
      self["title"] || fallback
    end

    def navigation
      Array(self["navigation"])
    end

    def social_links
      links = Array(self["social_links"])
      repo = github_repository
      links = [{ "icon" => "github", "url" => "https://github.com/#{repo}" }] if links.empty? && repo
      links
    end

    # owner/repo: Jekyll's repository site key, or the star button's.
    def github_repository
      dig("github_star", "repository") || self["repository"]
    end

    def github_star?
      enabled?("github_star") && !github_repository.nil?
    end

    def edit_link_pattern
      return nil unless enabled?("edit_link")

      pattern = dig("edit_link", "pattern")
      return pattern if pattern
      return nil unless self["repository"]

      "https://github.com/#{self['repository']}/edit/main/:path"
    end

    # rdocpress's own: where a method's View source link goes.
    def source_link_pattern
      return nil if self["source_link"] == false

      pattern = dig("source_link", "pattern")
      return pattern if pattern
      return nil unless github_repository

      "https://github.com/#{github_repository}/blob/main/:path#L:line"
    end

    def light_syntax_theme
      dig("syntax", "light_theme") || "github"
    end

    def dark_syntax_theme
      dig("syntax", "dark_theme") || "github.dark"
    end

    def labels
      section("labels")
    end

    def label(key, fallback)
      labels[key.to_s] || fallback
    end

    def footer
      return nil unless enabled?("footer", default: !self["footer"].nil?)

      section("footer")
    end

    # branding.logo, given as a path or a hash.
    def logo
      value = dig("branding", "logo")
      value = { "default" => value } if value.is_a?(String)
      value.is_a?(Hash) ? value : nil
    end

    # The title beside the logo: branding.site_title, the site title, or nil
    # for none.
    def site_title(fallback)
      value = dig("branding", "site_title")
      return nil if value == false

      value || fallback
    end

    def scroll_offset
      (dig("behavior", "scroll_offset") || 134).to_i
    end

    # The settings for one page, keyed by its file (docs/guide.md), with the
    # file's extension optional: {} for a page with none.
    def page(name)
      return {} unless name

      pages = section("pages")
      settings = pages[name] || pages[name.sub(/\.\w+\z/, "")]
      settings.is_a?(Hash) ? settings : {}
    end

    # A page setting the theme documents both at the top of front matter and
    # under its jekyll_vitepress: key, such as copy_page or prev.
    def page_option(name, key)
      settings = page(name)
      nested = settings["jekyll_vitepress"]
      return nested[key.to_s] if nested.is_a?(Hash) && nested.key?(key.to_s)

      settings[key.to_s]
    end

    # The GitHub Sponsors account from .github/FUNDING.yml, in the site's
    # folder or one above it.
    def funding_account
      dir = File.expand_path(@base_dir)
      loop do
        file = File.join(dir, ".github", "FUNDING.yml")
        if File.file?(file)
          data = YAML.safe_load_file(file) rescue nil
          account = data.is_a?(Hash) ? Array(data["github"]).first : nil
          return account if account
        end
        parent = File.dirname(dir)
        return nil if parent == dir

        dir = parent
      end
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
