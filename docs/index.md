## Write the guides, document the code, publish one site

Your guides are Markdown files beside your code. Your API is the comments RDoc already reads. Most Ruby projects publish them apart: a README or a docs site for the guides, rubydoc.info for the API. rdocpress builds both into one site, with one navigation and one search, in [VitePress](https://vitepress.dev)'s design: sidebar, outline, dark mode, callouts, and pages that change without reloading. It's a Ruby gem, so there's no Node.js and no JavaScript build.

```sh
gem install rdocpress
rdocpress build -- README.md docs lib
```

The site lands in `_site`, ready for any static host. [Getting started](getting-started.md) walks through a first site and publishing it on GitHub Pages.

## Examples that link to the API

Every class and method name in a code example links to its documentation, so readers move from a guide to the method it calls in one click. On [rubyllm.com](https://rubyllm.com), `chat.ask` in a guide opens `RubyLLM::Chat#ask`; here it's rdocpress's own code:

```ruby
config = Rdocpress::Config.load(".rdocpress.yml")
config.section("footer")
```

The class and both methods link to rdocpress's own API pages: `load`'s RBS signature says it returns a `Config`, so rdocpress knows what `config` is. A name it can't resolve stays plain text: it never guesses between two classes. [Linked code](linked-code.md) shows how far it follows.

## VitePress, for Ruby

VitePress set the standard for how documentation reads, but it runs on Node.js and knows nothing about your Ruby code. rdocpress gives a Ruby project the same design from the tools it already has: RDoc reads your guides and your comments, and one gem builds the site. [VitePress for Ruby](vitepress-for-ruby.md) compares it with VitePress, YARD and RDoc's own theme.

## Built for readers and machines

- **Search** over guides, classes and methods, with no server.
- **Copy page and View as Markdown** on every page, with `llms.txt` and `llms-full.txt`.
- **SEO and sharing**: canonical links, Open Graph cards, JSON-LD, `sitemap.xml`, and a drawn preview image for every page.
- **Versions**: stable at the root, the next release at `/next/`, and older major lines, each built from its own code.
