## Write the guides, document the code, publish one site

Your guides are Markdown files beside your code. Your API is the comments RDoc already reads. rdocpress builds both into one site with the [Jekyll VitePress Theme](https://jekyll-vitepress.dev)'s design: the sidebar, outline, search, dark mode and callouts, with pages that change without reloading.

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

## One set of settings, two generators

rdocpress reads the Jekyll VitePress Theme's settings under the same names. A site moves from Jekyll to RDoc by copying its configuration into `.rdocpress.yml`, and the theme's documentation applies to both. [Jekyll VitePress parity](jekyll-vitepress-parity.md) lists every setting and where rdocpress stands on it.

## Built for readers and machines

- **Search** over guides, classes and methods, with no server.
- **Copy page and View as Markdown** on every page, with `llms.txt` and `llms-full.txt`.
- **SEO and sharing**: canonical links, Open Graph cards, JSON-LD, `sitemap.xml`, and a drawn preview image for every page.
- **Versions**: stable at the root, the next release at `/next/`, and older major lines, each built from its own code.
