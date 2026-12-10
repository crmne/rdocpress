# frozen_string_literal: true

require "rouge"
require "prism"

module Rdocpress
  # Highlights code with Rouge, the highlighter the Jekyll VitePress theme
  # uses, so both themes colour code the same way.
  module Highlighter
    module_function

    ALIASES = {
      "rb" => "ruby", "irb" => "ruby", "erb" => "erb", "sh" => "shell", "bash" => "shell",
      "zsh" => "shell", "shell" => "shell", "console" => "console", "text" => "plaintext",
      "txt" => "plaintext", "plain" => "plaintext", "plaintext" => "plaintext", "c" => "c"
    }.freeze

    # The language a block is in: its fence's language, or Ruby when an
    # untagged block parses as Ruby, the way RDoc itself decides.
    def language_for(name, text)
      name = name.to_s.strip.downcase
      if name.empty?
        return Prism.parse_success?(text) ? "ruby" : "plaintext"
      end

      ALIASES.fetch(name, name)
    end

    def lexer_for(language)
      Rouge::Lexer.find_fancy(language) || Rouge::Lexers::PlainText.new
    rescue StandardError
      Rouge::Lexers::PlainText.new
    end

    # HTML of the tokens inside <code>.
    def highlight(text, language)
      Rouge::Formatters::HTML.new.format(lexer_for(language).lex(text))
    end

    def css(light_name, dark_name)
      light = Rouge::Theme.find(light_name) || Rouge::Theme.find("github")
      dark = Rouge::Theme.find(dark_name) || Rouge::Theme.find("github.dark")
      [
        light.render(scope: ".vp-doc .highlighter-rouge .highlight"),
        dark.render(scope: ".dark .vp-doc .highlighter-rouge .highlight")
      ].join("\n")
    end
  end
end
