# rdocpress

VitePress-style documentation for RDoc. It brings the [Jekyll VitePress Theme](https://jekyll-vitepress.dev) look to `rdoc`: the same nav, sidebar, outline, search, dark mode, callouts and code blocks, with Turbo page changes, and code examples whose class and method names link to their documentation.

```sh
gem install rdocpress
rdoc -f rdocpress --main README.md README.md docs lib
```

## What you get

- **The Jekyll VitePress Theme's design**, from the same CSS and JavaScript.
- **Turbo page changes.** The sidebar, nav and outline stay in place while only the page content changes. Opened from disk (`file://`), pages load whole instead.
- **Rouge highlighting** for every language, with the theme's light and dark GitHub styles, language labels, copy buttons and titled code blocks with file icons.
- **Linked code.** In examples and in each method's source, names link to their documentation:
  - constants and constant paths, resolved from the class the example documents (`RubyLLM::Chat`, `Chat`, `::Chat`);
  - methods called on a class (`RubyLLM.chat`, `Chat.new`);
  - methods called on what a method returns, read from its RBS signature (inline `#:` comments or `sig/` files) or, without one, from its source when it ends in `self` or `SomeClass.new(...)`;
  - methods called on local variables assigned that way (`chat = RubyLLM.chat; chat.ask "Hi"`);
  - on a class's own page, methods called on a variable named after it (`chat.ask` in `Chat`'s docs);
  - in a method's source, other methods of the same class.

  A name it cannot resolve stays plain text: it never guesses between two classes.
- **API pages** with badges, inheritance and mixins, constants, attributes, class and instance methods, RBS signatures and collapsible source with a link to GitHub.
- **Search** over guides, classes and methods, which also works from `file://`.
- **Copy page and View as Markdown** on every page, and `llms.txt` listing the Markdown copies.
- **Edit links and last updated times** from git.

## Settings

Put a `.rdocpress.yml` in the directory you run `rdoc` from, or pass `--rdocpress-config FILE`:

```yaml
title: RubyLLM
description: One beautiful Ruby API for every AI provider.
github: crmne/ruby_llm       # Star button, edit and source links
branch: main                 # for those links; defaults to main
url: https://docs.example.com/   # canonical links

logo:
  light: images/logo.svg     # paths inside the docs, copied with --copy-files
  dark: images/logo-dark.svg
  width: 24
  height: 24

nav:
  - title: Guide
    link: index.html
    collections: [guide]     # highlighted on guide pages
  - title: API
    link: RubyLLM.html
    collections: [api]       # highlighted on API pages
  - title: Website
    link: https://rubyllm.com

social_links:
  - icon: discord
    link: https://discord.gg/example

sidebar:                     # optional; this is the default
  - title: Guide
    collection: guide        # the nav section its pages belong to
    pages:
      - README.md
      - page: docs/agents.md
        children:            # nested under it
          - docs/durable-agents.md
      - page: docs/coverage.md
        title: Coverage      # for pages whose heading is in raw HTML
  - title: API Reference
    api: true                # or a list of class names
    collapsed: true          # until you're on one of its pages

full_width:                  # pages shown on their own: no sidebar or outline
  - docs/coverage.md

syntax:
  light_theme: github
  dark_theme: github.dark
  file: docs/rouge_themes.rb # Rouge themes of your own, loaded first

typography:
  body_font_family: "'Inter', sans-serif"
  code_font_family: "'IBM Plex Mono', monospace"
  google_fonts_url: https://fonts.googleapis.com/css2?family=...  # false for none

tokens:                      # VitePress CSS variables
  light: { --vp-c-brand-1: "#B30000" }
  dark: { --vp-c-brand-1: "#ED3434" }

github_star: { text: Star, show_count: true }
github_sponsor: { user: crmne, text: Support, label: Support us on GitHub Sponsors }
gem_downloads: { name: ruby_llm, url: https://rubygems.org/gems/ruby_llm, show_count: true }

stylesheets: [css/site.css]  # paths from the site root
scripts: [js/site.js]
head: |                      # HTML for the head; relative URLs are from the site root
  <link rel="icon" href="images/favicon.ico">

home:                        # optional hero home page, with README below it
  hero:
    name: RubyLLM
    text: One API for ==every== AI provider   # ==text== is highlighted; HTML is allowed
    tagline: Chat, tools, agents and more
    install: gem install ruby_llm   # a command, a list, or { command:, label: }
    sponsor_text: Sponsor           # with install: a Star and Sponsor row
    badges:                         # a quiet row of links under it
      - gem_downloads
      - { text: GitHub trending, value: "#1 repo of the day", link: https://trendshift.io/... }
    actions:
      - text: Get started
        link: docs/getting-started_md.html
  features:
    - title: Chat
      details: Talk to any model.

urls:                        # optional: write pages at nicer addresses
  pages: ":name/"            # docs/guides/chat.md -> /chat/
  api: "api/:path"           # Foo::Bar -> /api/Foo/Bar.html
  overrides:                 # one page somewhere else
    docs/compare/other.md: compare/other/

redirects:                   # old address: a page file, class, or URL
  guides/chat: docs/guides/chat.md
  api/: Foo

footer:
  message: Released under the MIT License.
  show_on_docs: false

labels:
  guide: Guide
  api: API Reference
  introduction: Introduction
```

## Page addresses

RDoc names each page's file after its source: `docs/guides/chat.md` becomes `docs/guides/chat_md.html`, and `Foo::Bar` becomes `Foo/Bar.html`. With `urls`, rdocpress writes pages elsewhere and rewrites every relative link in them, so links in your Markdown, `rdoc-ref:` links and code links all follow. In a pattern, `:path` is the source file or class path without its extension and `:name` its last part. A pattern ending in `/` writes a folder with an `index.html`, linked as `chat/`. Each page's Markdown copy moves with it (`chat.md`), and so do the search index and `llms.txt`.

Folder addresses need a web server, as every static host provides: a browser opening the files from disk shows a folder listing instead. Without `urls`, pages keep RDoc's names and work from disk.

`redirects` writes a small page at each old address that sends readers on, keeping any `#anchor`.

## Markdown extras

Code block titles go after the language:

````markdown
```ruby title="config/initializers/ruby_llm.rb"
RubyLLM.configure { |config| config.openai_api_key = ENV["OPENAI_API_KEY"] }
```
````

`[config/initializers/ruby_llm.rb]` works too.

Callouts use GitHub's syntax:

```markdown
> [!TIP]
> Start with `RubyLLM.chat`.
```

`NOTE`, `TIP`, `IMPORTANT`, `WARNING` and `CAUTION` are supported. VitePress containers work when their fences stand in paragraphs of their own:

```markdown
::: warning Optional title

Any number of paragraphs, lists or code blocks.

:::
```

`info`, `note`, `tip`, `important`, `warning`, `danger`, `caution` and `details` are supported.

HTML blocks pass through as written when RDoc knows their outer tag, such as `<div>`, `<p>`, `<table>` or `<pre>`. Wrap other HTML (`<section>`, `<article>`) in a `<div>`. A `<pre class="ruby">` in raw HTML is highlighted and linked like a fenced block, and its other classes and `data-` attributes, `data-title` included, carry over to the code block.

rdoc's own settings belong in `.rdoc_options`, so a plain `rdoc` builds the site:

```yaml
generator_name: rdocpress
main_page: docs/index.md
static_path: [docs/assets]          # copied into the site root
autolink_excluded_words: [RubyLLM]  # names not linked when they appear in prose
```

## How it works

RDoc loads `lib/rdoc/discover.rb` from installed gems, which registers the `rdocpress` generator. It renders RDoc's classes and pages through its own templates and reshapes the HTML RDoc writes for each comment: code blocks are highlighted with Rouge and Ruby names linked through RDoc's store, and callouts and containers become the theme's custom blocks. RDoc itself is not changed.

RDoc links pages relative to each other, while Turbo keeps the nav and sidebar on screen across folders, so `rdocpress.js` makes their links absolute when a page loads and resolves the links in each page Turbo brings in against the page it came from.

## Known limits

- RDoc's Markdown parser leaves Markdown inside raw HTML blocks (such as `<div align="center">`) as text, and doesn't copy images a page links to. Copy them with `--copy-files`.
- `:section:` titles are not shown yet; their members are listed with the rest.
- RDoc chooses page paths (`docs/chat.md` becomes `docs/chat_md.html`), so there are no pretty URLs or redirects.
- The Jekyll theme's versions menu, unreleased banner and SEO metadata are not ported yet.

## Development

```sh
bundle install
npm install
bundle exec rake test                              # unit tests
script/sample-docs                                 # builds tmp/sample-docs
node test/browser/smoke.mjs tmp/sample-docs tmp/screenshots
ruby examples/ruby_llm/convert.rb ../ruby_llm-rdocpress   # RubyLLM's Jekyll docs to RDoc Markdown, once
script/ruby_llm-docs                               # builds that site into tmp/ruby_llm-docs
script/check-links tmp/ruby_llm-docs               # every internal link and anchor resolves
node test/browser/site.mjs tmp/ruby_llm-docs index.html "index.html>Get started"
```

## License

MIT
