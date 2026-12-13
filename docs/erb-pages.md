# ERB pages

Some pages are built from data: a table of supported providers, a list of sponsors, the current version in an install line. Jekyll renders Liquid for those. rdocpress renders ERB before RDoc reads the page, for pages whose settings say `erb: true`:

```yaml title=".rdocpress.yml"
data_dir: docs/_data
includes_dir: docs/_includes
pages:
  docs/sponsors.md: { erb: true }
```

```erb title="docs/sponsors.md"
# Sponsors

<% data.sponsors.each do |sponsor| -%>
- [<%= h sponsor.name %>](<%= sponsor.url %>)
<% end -%>
```

## What a page sees

The same names a Liquid page does:

- `site`: the settings in `.rdocpress.yml`, so `site.models.default_chat` reads a `models:` setting;
- `data`: the YAML and JSON files in `data_dir` (`_data` by default), by name, with a folder's files nested under its name;
- `version`: the version `rdocpress build` is building, with `id`, `kind`, `title` and `release`;
- `include "name.html", key: value`: renders an ERB file from `includes_dir` (`_includes` by default), where `include.key` is the value;
- `h`: escapes HTML.

Write `<%%` for a literal `<%` in a code block. The page's Markdown copy is what the ERB rendered.
