# Known limits

- RDoc's Markdown parser leaves Markdown inside raw HTML blocks (such as `<div align="center">`) as text, and doesn't copy images a page links to. Put images in a folder under `static_path`, or copy them with `--copy-files`.
- `:section:` titles are not shown yet; their members are listed with the rest.
- RDoc's Markdown has no front matter, so each page's settings live in `.rdocpress.yml` under `pages:`.
- RDoc escapes inline HTML. Raw HTML works as a block with an outer tag RDoc knows, such as `<div>`.
- Liquid has no RDoc equivalent: write links as relative `.md` links or `rdoc-ref:`, and build pages from data with [ERB](erb-pages.md).

Found something else? [Open an issue](https://github.com/crmne/rdocpress/issues).
