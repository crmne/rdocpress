# frozen_string_literal: true

require "cgi/escape"
require "erb"
require "json"
require "yaml"

module Rdocpress
  # Pages built from data, as Jekyll builds them from _data with Liquid: a
  # Markdown page whose settings say erb: true is rendered with ERB before
  # RDoc reads it.
  #
  #   pages:
  #     docs/sponsors.md: { erb: true }
  #
  # The data are the YAML and JSON files in the data_dir setting (_data by
  # default, as in Jekyll), under their names: docs/_data/sponsors.yml is
  # data["sponsors"], and a folder's files nest under its name.
  #
  #   <% data["sponsors"].each do |sponsor| -%>
  #   - [<%= h sponsor["name"] %>](<%= sponsor["url"] %>)
  #   <% end -%>
  module ErbPages
    module_function

    # The files in the data_dir setting, from the folder rdoc runs in.
    def data(config)
      folder = File.expand_path(config["data_dir"] || "_data", config.base_dir)
      (@data ||= {})[folder] ||= read_folder(folder)
    end

    def read_folder(folder)
      return {} unless File.directory?(folder)

      Dir.children(folder).sort.each_with_object({}) do |entry, data|
        path = File.join(folder, entry)
        if File.directory?(path)
          data[entry] = read_folder(path)
        elsif (value = read_file(path)) != :skip
          data[File.basename(entry, ".*")] = value
        end
      end
    end

    def read_file(path)
      case File.extname(path)
      when ".json" then JSON.parse(File.read(path))
      when ".yml", ".yaml" then YAML.safe_load_file(path, aliases: true, permitted_classes: [Date, Time])
      else :skip
      end
    end

    def render(source, file:, config:)
      context = Context.new(data(config), config.data)
      template = ERB.new(source, trim_mode: "-")
      template.filename = file
      template.result(context.instance_eval { binding })
    end

    # What a page's ERB sees: data, the site's settings, and h to escape HTML.
    class Context
      attr_reader :data, :site

      def initialize(data, site)
        @data = data
        @site = site
      end

      def h(value) = CGI.escapeHTML(value.to_s)
    end

    # Reads a page set to erb: true as the Markdown its ERB renders.
    class Parser < ::RDoc::Parser::Markdown
      parse_files_matching(/\.(md|markdown)\z/)

      def initialize(top_level, content, options, stats)
        path = options.respond_to?(:rdocpress_config) ? options.rdocpress_config : nil
        config = Config.load(path, base_dir: options.root.to_s)
        if config.page(top_level.relative_name)["erb"] == true
          content = ErbPages.render(content, file: top_level.absolute_name, config: config)
        end
        super
      end
    end
  end
end
