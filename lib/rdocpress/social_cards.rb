# frozen_string_literal: true

require "fileutils"
require_relative "social_cards/drawing"

module Rdocpress
  # Gives every page that has a title and no image of its own a generated
  # link preview card, as Jekyll VitePress does with seo.social_cards: its
  # title, its description, the sidebar group it sits in, its address and the
  # site logo, in the site's colours. The drawing is the theme's own
  # (social_cards/drawing.rb). Cards are cached in .rdocpress-cache/ (or
  # RDOCPRESS_CACHE_DIR) by their content, so a build only draws the ones
  # that changed.
  module SocialCards
    OUTPUT = "assets/images/social"

    # Writes the cards for the generator's pages into its output and returns
    # { page path => image setting }; {} when cards are off or libvips is
    # missing.
    def self.write(generator, pages)
      settings = settings_for(generator.config)
      return {} unless settings && vips_available?

      Writer.new(generator, settings).write(pages)
    rescue StandardError => e
      warn "rdocpress: social card generation failed: #{e.message}"
      {}
    end

    def self.settings_for(config)
      seo = config["seo"]
      return unless seo.is_a?(Hash)

      value = seo["social_cards"]
      value = {} if value == true
      value.is_a?(Hash) && value.fetch("enabled", true) != false ? value : nil
    end

    def self.vips_available?
      return @vips_available unless @vips_available.nil?

      require "vips"
      @vips_available = true
    rescue LoadError
      warn 'rdocpress: seo.social_cards needs the ruby-vips gem and libvips. Add gem "ruby-vips" to your Gemfile.'
      @vips_available = false
    end

    # The cards of one build.
    class Writer
      def initialize(generator, settings)
        @generator = generator
        @config = generator.config
        @settings = settings
        @output = settings.fetch("output", OUTPUT).to_s.delete_prefix("/").delete_suffix("/")
        cache_root = ENV.fetch("RDOCPRESS_CACHE_DIR") { File.join(generator.base_dir.to_s, ".rdocpress-cache") }
        @cache = File.join(cache_root, "social-cards")
        @style = Style.new(tokens: @config.dig("tokens", "light"), settings: settings, logo: logo_file,
                           resolve: ->(path) { site_file(path) })
      end

      def write(pages)
        FileUtils.mkdir_p(@cache)
        target = @generator.outputdir + @output
        target.mkpath
        pages.each_with_object({}) do |page, images|
          next unless card?(page)

          card = card_for(page)
          source = File.join(@cache, "#{card.digest}.png")
          card.render(source) unless File.exist?(source)
          name = filename(page)
          FileUtils.cp(source, target + name)
          images[page.path] = { "path" => "/#{@output}/#{name}", "width" => WIDTH, "height" => HEIGHT, "alt" => card.title }
        end
      end

      private

      def card?(page)
        data = @generator.page_settings(page)
        return false if page.title.to_s.strip.empty? || data["social_card"] == false || data["seo"] == false

        !(data["image"] || (data["seo"].is_a?(Hash) && data["seo"]["image"]))
      end

      # A page's social_card title, description and label when it sets them,
      # else its title, its seo.share_description or description, and the
      # sidebar group it sits in.
      def card_for(page)
        data = @generator.page_settings(page)
        card = data["social_card"].is_a?(Hash) ? data["social_card"] : {}
        page_seo = data["seo"].is_a?(Hash) ? data["seo"] : {}
        home_title = @settings["home_title"].to_s.strip
        home = page.path == "index.html" && !home_title.empty? && !card["title"]
        Card.new(
          @style,
          title: home ? home_title : card["title"] || page.title,
          description: card["description"] || page_seo["share_description"] || @generator.page_description(page) ||
                       @config["description"],
          label: card.key?("label") ? card["label"] || nil : group_title(page),
          address: address(page), home: home
        )
      end

      def group_title(page)
        @generator.sidebar_groups.find do |group|
          contains = lambda do |nodes|
            Array(nodes).any? { |node| node[:path] == page.path || contains.call(node[:children]) }
          end
          contains.call(group[:items])
        end&.dig(:title)
      end

      def url(page)
        page.kind == :home ? "" : @generator.paths.url(page.path)
      end

      # host/base/page, without the scheme or a closing slash.
      def address(page)
        absolute = @generator.seo.absolute_url(url(page))
        return absolute.sub(%r{\A[a-z]+://}i, "").delete_suffix("/") if absolute

        "#{@generator.root_path}#{url(page)}".delete_suffix("/")
      end

      def filename(page)
        slug = url(page).delete_suffix("/").delete_suffix(".html").tr("/", "-")
        "#{slug.empty? ? 'index' : slug}.png"
      end

      # social_cards.logo, else the light (or only) branding logo, else logo.
      def logo_file
        path = @settings["logo"]
        if path.nil?
          branding = @config.dig("branding", "logo")
          path = branding.is_a?(Hash) ? branding["light"] || branding["default"] : branding
          path ||= @config["logo"]
        end
        return if path == false || path.to_s.strip.empty? || path.to_s.match?(%r{\A[a-z]+://}i)

        site_file(path)
      end

      # A path as the site serves it (/assets/logo.svg) or as the project
      # holds it: the file in one of the static folders, else in the project.
      def site_file(path)
        relative = path.to_s.delete_prefix("/")
        @generator.options.static_path.each do |dir|
          file = File.expand_path(relative, File.expand_path(dir, @generator.base_dir.to_s))
          return file if File.file?(file)
        end
        File.expand_path(relative, @generator.base_dir.to_s)
      end
    end
  end
end
