# Customizing

## Colours and fonts

The theme is styled with VitePress's CSS variables. Set any of them for light and dark mode under `tokens`:

```yaml title=".rdocpress.yml"
tokens:
  light:
    --vp-c-brand-1: "#B30000"
    --vp-c-bg: "#f7f3f1"
  dark:
    --vp-c-brand-1: "#ED3434"
typography:
  body_font_family: "'Inter', sans-serif"
  heading_font_family: "'Lora', serif"
  code_font_family: "'IBM Plex Mono', monospace"
  google_fonts_url: https://fonts.googleapis.com/css2?family=Lora:wght@600&display=swap
```

Inter comes with rdocpress. `typography.fonts` serves your own fonts instead, each with a `family`, `src`, `weight` and `preload`.

Code is highlighted with Rouge's `github` and `github.dark` themes. `syntax.light_theme` and `dark_theme` pick other Rouge themes, and `syntax.file` loads a Ruby file that defines your own.

## Stylesheets and scripts

```yaml
stylesheets: [css/site.css]     # paths from the site root
scripts: [js/site.js]
pages:
  docs/catalog.md: { stylesheets: [css/catalog.css], scripts: [js/catalog.js], turbo: false }
```

A page's own `stylesheets` and `scripts` load only on that page. Pages change through Turbo, so a script that sets up a page should listen for `turbo:load` as well as the first load. `turbo: false` makes links to a page load it in full, for pages whose scripts expect a fresh page.

Put the files in a folder listed under `static_path` in `.rdoc_options`, which rdoc copies into the site root.

## HTML hooks

HTML for the hooks Jekyll VitePress has as includes goes in files beside the settings, with relative URLs from the site root:

- `.rdocpress/head_end.html`, at the end of every page's `<head>`;
- `.rdocpress/doc_footer_end.html`, after each page's footer;
- `.rdocpress/layout_end.html`, at the end of the layout.

## Replacing templates

A template of the same name in `.rdocpress/templates/` replaces rdocpress's own. To change the header button, copy `nav_cta.erb` from rdocpress's `lib/rdocpress/templates/` to `.rdocpress/templates/nav_cta.erb` and edit it. The templates are ERB, and see the same helpers rdocpress's own do.
