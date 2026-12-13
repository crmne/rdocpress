# RDocPress

VitePress for Ruby: a documentation generator that builds your Markdown guides and your RDoc API into one site, with [VitePress](https://vitepress.dev)'s nav, sidebar, outline, search, dark mode, callouts and code blocks, Turbo page changes, and code examples whose class and method names link to their documentation. One gem, no Node.js.

The documentation is at [rdocpress.dev](https://rdocpress.dev), built with RDocPress.

```sh
gem install rdocpress
rdoc -f rdocpress --main README.md README.md docs lib   # or: rdocpress build -- README.md docs lib
```

## What you get

- **VitePress's design**, from the same CSS and JavaScript as the [Jekyll VitePress Theme](https://jekyll-vitepress.dev).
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
- **Copy page and View as Markdown** on every page, with `llms.txt` and `llms-full.txt`.
- **SEO and sharing**: titles, descriptions, canonical links, Open Graph and Twitter cards, JSON-LD, `sitemap.xml` and `robots.txt`.
- **Versions**: stable, next and older major lines, with the version menu and banner.
- **Edit links and last updated times** from git.

## Settings

RDocPress reads the [Jekyll VitePress Theme's settings](https://jekyll-vitepress.dev/configuration-reference/) under the same names, so a site moving from Jekyll keeps its configuration. Put them in a `.rdocpress.yml` in the directory you run `rdoc` from, or pass `--rdocpress-config FILE`. A `jekyll_vitepress:` block is read too, and what Jekyll keeps in data files goes under `navigation`, `sidebar`, `social_links` and `versions`. [docs/jekyll-vitepress-parity.md](docs/jekyll-vitepress-parity.md) lists every setting and where RDocPress stands on it.

```yaml
title: RubyLLM
description: One beautiful Ruby API for every AI provider.
url: https://rubyllm.com        # canonical links, sitemap.xml, robots.txt
repository: crmne/ruby_llm      # Star button, edit and source links

branding:
  logo:
    default: images/logo.svg    # paths inside the docs' static files
    dark: images/logo-dark.svg
  site_title: false             # the logo alone

navigation:
  - title: Guide
    url: index.html
    collections: [guide]        # highlighted on guide pages
  - title: API
    url: RubyLLM.html
    collections: [api]
nav_cta: { text: Get started, url: docs/getting-started.md }

social_links:
  - icon: discord
    url: https://discord.gg/example

sidebar:                        # optional; this is the default
  - title: Guide
    collection: guide           # the nav section its pages belong to
    pages:
      - README.md
      - page: docs/agents.md
        children: [docs/durable-agents.md]
  - title: API Reference
    api: true                   # or a list of class names
    collapsed: true

pages:                          # each page's front matter, by file
  README.md:
    layout: home                # the hero home page, with README below it
    hero:
      name: RubyLLM
      text: One API for ==every== AI provider
      install: gem install ruby_llm
      actions: [{ text: Get started, link: docs/getting-started.md }]
    features:
      - { title: Chat, details: Talk to any model. }
  docs/chat.md:
    permalink: /chat/           # its own address
    redirect_from: [/guides/chat/]
    description: Talk to any model.
    seo: { title: Chat with any LLM in Ruby }
  docs/coverage.md:
    layout: page                # full width: no sidebar or outline
    llms: false

urls:                           # write every page at nicer addresses
  pages: ":name/"               # docs/guides/chat.md -> /chat/
  api: "api/:path"              # Foo::Bar -> /api/Foo/Bar.html
redirects:                      # old address: a page file, class, or URL
  api/: Foo

seo:
  page_type: TechArticle
  publisher: { type: Organization, name: RubyLLM, url: https://rubyllm.com }
  social_cards:                 # a preview image for every page (needs libvips)
    home_title: "The\n==Ruby AI framework=="
    fonts: { title: { name: Lora SemiBold, file: fonts/Lora-SemiBold.ttf } }
llms:
  title: RubyLLM Documentation
  full: true                    # llms-full.txt beside llms.txt
  intro: docs/llms_intro.md     # after the title; {version} is the version documented
  markdown_links: true          # link each page's .md copy
  areas: docs/llms_areas.yml    # one llms-<id>.txt per area

syntax: { light_theme: github, dark_theme: github.dark, file: docs/rouge_themes.rb }
typography: { body_font_family: "'Inter', sans-serif" }
tokens:                         # VitePress CSS variables
  light: { --vp-c-brand-1: "#B30000" }
  dark: { --vp-c-brand-1: "#ED3434" }
github_star: { text: Star, show_count: true }
github_sponsor: { user: crmne, text: Sponsor }
gem_downloads: { name: ruby_llm, show_count: true }
edit_link: { text: Edit this page }
last_updated: { text: Last updated, format: "%-d %b %Y" }
footer:
  message: Released under the MIT License.
  brands:                       # logo links after the message
    - { name: My Product, url: https://product.example.com, logo: { light: images/product.svg, dark: images/product-dark.svg }, height: 32 }
  more: { text: and more, url: https://example.com/projects }
  built_with: true              # "Docs built with rdocpress"
branding:
  favicon: { svg: images/logo.svg, png: { path: images/favicon-96.png, sizes: 96x96 }, apple_touch_icon: images/apple.png, manifest: site.webmanifest, app_title: My Project }
analytics: { plausible: https://plausible.io/js/pa-XXXXXXXX.js }

stylesheets: [css/site.css]     # paths from the site root
scripts: [js/site.js]
pages:
  docs/catalog.md: { stylesheets: [css/catalog.css], scripts: [js/catalog.js], turbo: false }
```

A page's own `stylesheets` and `scripts` load only on that page. `turbo: false` makes links to it load it in full, for pages whose scripts expect a fresh page. `typography.fonts` serves your own fonts (`family`, `src`, `weight`, `preload`) and `typography.heading_font_family` sets the headings' font, as in Jekyll VitePress.

`seo.social_cards` draws a 1200×630 link preview for every page without an image of its own, with the page's title, description, sidebar group, address and your logo, in your `tokens.light` colours. The drawing is Jekyll VitePress's own, so a site's cards look the same under both, and the settings are the theme's (`home_title`, `logo`, `logo_height`, `colors`, `fonts`, `output`, and per page `social_card: false` or its `title`, `description` and `label`). It needs libvips and `gem "ruby-vips"`; cards are cached in `.rdocpress-cache/`, which belongs in `.gitignore`.

`llms.areas` splits the full text into one `llms-<id>.txt` file per area: each area has an `id`, `title`, `description`, and the `pages` (file names) and `collections` (sidebar `collection`, `api` for the API reference) it holds. A page's `llms_area` setting picks its area, or `false` keeps it out. Jekyll VitePress renders Liquid in `llms.intro`; RDoc has none, so RDocPress replaces `{version}` instead.

HTML for the hooks Jekyll VitePress has as includes goes in files beside the settings, with relative URLs from the site root: `.rdocpress/head_end.html`, `.rdocpress/doc_footer_end.html` and `.rdocpress/layout_end.html`. A template of the same name in `.rdocpress/templates/` replaces RDocPress's own, such as `.rdocpress/templates/nav_cta.erb`.

## Versions

`rdocpress build` builds the site, and with `versions` set, every version of it, as `jekyll-vitepress build` does: the newest release tag at the root, the checkout at `/next/`, and the newest release of each major line under `keep` at `/v1/`. Each release is checked out in a Git worktree and documented by its own rdoc run, so each version's API reference matches its code. Unreleased and older versions get a banner pointing to the stable docs, and `noindex` unless `seo.index_versions` is set.

```yaml
versions:
  next: true
  keep:
    - major: 1
      redirect_missing: true    # pages gone since 1.x redirect into /v1/
  overlay: [.rdocpress.yml]     # files from the checkout put into each release
  items:                        # extra entries in the version menu
    - { title: "0.x", url: /v0/ }  # a version built some other way, such as a frozen copy
    - { title: Changelog, url: https://github.com/crmne/ruby_llm/releases }
build:
  files: [README.md, docs, lib] # what rdoc documents
  after_build: bin/build-extras "$RDOCPRESS_VERSION_OUTPUT"
```

`rdocpress serve` builds the site, serves it on port 4000, and builds the checkout again when a file changes. Under `build`, `before_build` and `after_build` run before and after each version's rdoc run, and `after_assemble` once the whole site is in place, each a shell command (or a list of them) run from the docs directory. Build hooks get `RDOCPRESS_DOCS`, `RDOCPRESS_SITE`, `RDOCPRESS_VERSION_ID`, `_KIND`, `_REF`, `_SOURCE`, `_ROOT`, `_OUTPUT`, `_BASEURL` and `_URL`, and the same values under Jekyll VitePress's `VITEPRESS_` names.

## Page addresses

RDoc names each page's file after its source: `docs/guides/chat.md` becomes `docs/guides/chat_md.html`, and `Foo::Bar` becomes `Foo/Bar.html`. With `urls` or a page's `permalink`, RDocPress writes pages elsewhere and rewrites every relative link in them, so links in your Markdown, `rdoc-ref:` links and code links all follow. In a pattern, `:path` is the source file or class path without its extension and `:name` its last part. A pattern ending in `/` writes a folder with an `index.html`, linked as `chat/`. Each page's Markdown copy moves with it (`chat.md`), and so do the search index and `llms.txt`.

Folder addresses need a web server, as every static host provides: a browser opening the files from disk shows a folder listing instead. Without them, pages keep RDoc's names and work from disk.

`redirects` and `redirect_from` write a small page at each old address that sends readers on, keeping any `#anchor`.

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

The theme's buttons go in a page as a `<div>` in a paragraph of its own, as RDoc escapes inline HTML: `<div data-rdocpress="github-star"></div>`, `github-sponsor`, `gem-downloads`, or `download` for the hero's download tabs. `data-repository`, `data-user`, `data-gem` and `data-text` set them as the Jekyll includes' parameters do.

A page whose settings say `erb: true` is rendered with ERB before RDoc reads it, as Jekyll renders Liquid. It sees the same names a Liquid page does: `site` (the settings, so `site.models.default_chat` reads a `models:` setting), `data` (the YAML and JSON files in `data_dir`, `_data` by default, by name, a folder's files nested under its name), `version` (the version `rdocpress build` is building: `id`, `kind`, `title`, `release`), `include "name.html", key: value` (renders an ERB file from `includes_dir`, `_includes` by default, where `include.key` is the value) and `h` to escape HTML. Write `<%%` for a literal `<%` in a code block. The page's Markdown copy is what the ERB rendered.

```yaml
data_dir: docs/_data
includes_dir: docs/_includes
pages:
  docs/sponsors.md: { erb: true }
```

```erb
<% data.sponsors.each do |sponsor| -%>
- [<%= h sponsor.name %>](<%= sponsor.url %>)
<% end -%>
```

A page given `permalink: /404.html` is the site's 404 page: it stays out of the sidebar, the sitemap and `llms.txt`, and its links work from any address.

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
- Settings for each page live in `.rdocpress.yml` under `pages:`, as RDoc's Markdown has no front matter.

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
