# Jekyll VitePress Parity

RDocPress is the [Jekyll VitePress Theme](https://jekyll-vitepress.dev) for RDoc: the same look, the same features and the same settings, with RDoc building the site. A site moves from one to the other by copying its settings, and the theme's documentation applies to both.

This page lists every Jekyll VitePress feature and where RDocPress stands on it. It is checked against Jekyll VitePress 1.15.

## Decisions

### Settings use Jekyll VitePress's names

Jekyll VitePress keeps its settings in three places: site keys at the top of `_config.yml` (`title`, `description`, `url`, `baseurl`, `lang`, `author`, `twitter`, `logo`), the theme's own keys under `jekyll_vitepress:`, and `_data/navigation.yml`, `sidebar.yml`, `social_links.yml` and `versions.yml`.

RDocPress reads one file, `.rdocpress.yml`, with the same keys in the same shapes:

- the site keys at the top, as in `_config.yml`;
- the `jekyll_vitepress:` keys at the top too, since the whole file belongs to the theme (`branding`, `tokens`, `seo`, `versions` and so on);
- the data files as top-level keys named after them: `navigation`, `sidebar`, `social_links`, `versions`.

Moving a site over means copying the `jekyll_vitepress:` block up one level and pasting each data file under its name. Where a key's meaning depends on Jekyll, such as `collection` in the sidebar, RDocPress keeps the key and the reference below says what it means in RDoc.

RDocPress's earlier names (`nav`, `home`, `logo` at the top, `site_title`, social `link`) become the theme's (`navigation`, the home page's `hero` and `features`, `branding.logo`, `branding.site_title`, social `url`). RDocPress has no release yet, so they change without aliases.

### Per-page settings live in `.rdocpress.yml`

Jekyll VitePress reads per-page settings from front matter. RDoc pages have none: RDoc shows a front matter block as text, and only `.rdoc` files get RDoc's `:name: value` directives. So per-page settings go under `pages:`, keyed by the page's file, with the front matter keys exactly as the theme documents them:

```yaml
pages:
  docs/index.md:
    layout: home
    hero: { name: My Project, install: gem install my_project }
  docs/guides/auth.md:
    description: Authenticate API requests with scoped access tokens.
    image: { path: images/auth-card.png, alt: The auth flow }
    seo: { type: Article }
```

Most pages need no entry. The title comes from the page's first heading. The description comes from its first paragraph. In `.rdoc` files, RDoc's own `:description:` style directives set the same keys.

### Versions are separate rdoc runs

`rdocpress build` does what `jekyll-vitepress build` does. It finds the newest release tag, checks each version out in a Git worktree, runs `rdoc` there with the current RDocPress, and puts the sites together: stable at `/`, the checkout at `/next/`, and kept major versions at `/v1/`. Each version is built from its own sources, so its API reference matches its code. `rdocpress serve` previews the same site and rebuilds the checkout's version on changes.

## Feature list

Status: **done**; **partial**, with what's missing; **to build**; or **RDoc's way**, where the feature exists but works differently because RDoc builds the site.

### Layout and navigation

| Feature | Status |
|---|---|
| Top nav, mobile nav, social links | done, with `url` and `icon_svg` |
| Header call to action (`nav_cta`) | done |
| Sidebar from collections, nested pages, `collapsed` | RDoc's way: `sidebar` lists pages by file, since RDoc has no collections; `children` nests them. `nav_order` and `parent` front matter become their order in the list |
| API reference in the sidebar | RDocPress extension: an `api: true` group |
| Right outline, `labels.outline` | done |
| Turbo Frame page changes | done |
| Appearance switcher, its labels | done |
| `behavior.scroll_offset` | done |
| `layout: home`: hero, actions, image, features | done, with `hero.logo` and its `size`, and features' `target` and `rel` |
| Hero `install`, `==highlight==`, Star and Sponsor row, `note`, `badges`, `sponsor_text`, `social` | done |
| Hero `install_next` | done |
| Hero `download` (app downloads with tabs) | done |
| Full-width pages | RDocPress extension: `full_width` (per page: `layout: page` to consider) |
| `markdown_styles: false`, `auto_title` | done, as `pages:` keys |
| Doc footer: pager, edit link, last updated | done |
| Per-page `prev`/`next`, `footer`, `doc_footer`, `edit_link`, `last_updated` switches | done, as `pages:` keys |
| `last_updated.format` (`vitepress` or strftime), `last_updated_at` | done: `vitepress` or strftime, and `last_updated_at` |
| Site footer, `show_on_docs` | done |
| 404 page | done: a page with `permalink: /404.html`, outside the sidebar, sitemap and `llms.txt`, linking from the site root |

### Content

| Feature | Status |
|---|---|
| Code blocks: copy button, language label, file titles, Rouge themes | done |
| File icons in code block titles | to check |
| Code names linked to the API | RDocPress extension |
| Heading anchors, external link marks, tables | done |
| `::: tip` style containers (`info`, `note`, `tip`, `important`, `warning`, `danger`, `caution`, `details`) | done |
| Callouts `{: .note }` | RDoc's way: `> [!NOTE]` (GitHub alerts), since RDoc has no kramdown attributes |
| Inline labels `{: .label .label-green }` | RDoc's way: raw HTML `<span class="VPBadge tip">` (to document) |
| Page-level buttons (`{% include github_star_button.html %}` and the rest) | done: `<div data-rdocpress="github-star"></div>` (or `github-sponsor`, `gem-downloads`, `download`) in a paragraph of its own, with `data-repository`, `data-user`, `data-gem` and `data-text` |
| Copy page, View as Markdown | done, with per-page `copy_page: false` |
| Local search | done (RDoc's names in the index, plus classes and methods) |

### Metric buttons

| Feature | Status |
|---|---|
| GitHub star button, live count | done |
| Star count read at build time (`count`, `fetch_count`, `JEKYLL_VITEPRESS_OFFLINE`) | done: `count`, `fetch_count`, `GITHUB_TOKEN`, and `JEKYLL_VITEPRESS_OFFLINE` or `RDOCPRESS_OFFLINE` |
| GitHub Sponsor button, `.github/FUNDING.yml` fallback | done |
| Gem downloads button | done |

### SEO and discovery

| Feature | Status |
|---|---|
| Unique title and description, warnings when missing | done: warns about missing and repeated titles and descriptions |
| `seo.title_separator`, `title_template`, `full_title`, `share_title`, `share_description` | done |
| Absolute canonical URL, `canonical_url` | done |
| Robots directive, `noindex`, `nofollow`, `seo.index` | done |
| Open Graph and Twitter cards, `twitter`, `facebook` keys | done |
| Social image: `seo.image`, page `image`, SVG skipped | done |
| Generated social cards, `seo.social_cards`, page `social_card` | done, with the theme's own drawing code, copied by `script/sync-theme` |
| `branding.favicon`, `typography.fonts`, `typography.heading_font_family` | done |
| `analytics.plausible` | done |
| Site and page `stylesheets` and `scripts`, page `turbo: false` | done |
| `footer.brands`, `footer.more`, `footer.built_with` | done, with "Docs built with RDocPress" |
| JSON-LD: `WebSite`, `WebPage`/`Article`, publisher, author, breadcrumbs from the sidebar | done |
| `seo.software` (`SoftwareSourceCode` on the home page) | done, from `seo.software` |
| `alternates` (hreflang), `webmaster_verifications` | done |
| `sitemap.xml` with Git `lastmod`, `robots.txt`, `robots_txt_rules` | done |
| `llms.txt` | done: sidebar order with descriptions, `llms.title`, `description`, `details` |
| `llms.intro`, `markdown_links`, `areas`, `inline_limit`, page `llms_area` | done; `intro` takes `{version}` where the theme renders Liquid |
| `llms-full.txt`, `llms.full` | done |
| Per-page `seo: false`, `sitemap: false`, `llms: false` | done |
| `.md` copies marked `nofollow` and kept out by `robots.txt` | done |
| IndexNow submission | done: `.github/scripts/indexnow.rb`, run by the publishing workflow when a site vendors it |

### Versions, building and publishing

| Feature | Status |
|---|---|
| `versions`: stable at `/`, `next`, `keep` majors, `redirect_missing`, `tag_prefix`, `overlay` | done: `rdocpress build`, each release in a Git worktree with its own rdoc run |
| Version selector, `_data/versions.yml` items | done: the version menu, with `versions.items` for extra entries |
| Banner on `/next/` and older versions, its labels | done |
| Version labels in titles; `noindex` and empty sitemaps for other versions; `seo.index_versions` | done |
| `build.before_build`, `after_build`, `after_assemble` hooks and their variables | done: `RDOCPRESS_*` variables, plus the `VITEPRESS_*` names |
| `baseurl` | done: `baseurl` and `--baseurl` |
| Build and serve commands | done: `rdocpress build`, `rdocpress serve` |
| Reusable GitHub Pages workflow | done: `crmne/rdocpress/.github/workflows/publish-docs.yml` |
| Redirects (`jekyll-redirect-from`) | done: `redirects` |
| Pretty page addresses (permalinks) | RDoc's way: `urls` |

### Extending

| Feature | Status |
|---|---|
| Hooks `head_end`, `doc_footer_end`, `layout_end` | done: `.rdocpress/head_end.html`, `doc_footer_end.html`, `layout_end.html` |
| Overriding any include or the layout | done: `.rdocpress/templates/NAME.erb` replaces the template of that name |
| Site stylesheets and scripts | done: `stylesheets`, `scripts` |
| Brand tokens, typography, bundled Inter, `google_fonts_url` | done |
| The theme's CSS and JavaScript kept in step | done: `script/sync-theme TAG` copies them from a release and records checksums in `assets/theme.json`, which a test checks |

## Not possible in RDoc

Nothing on Jekyll VitePress's list is impossible. What changes is the syntax:

- Liquid (`{% link %}`, `{{ site.x }}`, `{% include %}`) has no RDoc equivalent. Links are plain relative `.md` links or `rdoc-ref:`, values are written out, and the theme's includes become HTML placeholders. Pages built from settings and data files use ERB instead: `erb: true` in a page's settings, with `site`, `data` (`data_dir`), `version` and `include` (`includes_dir`) under Liquid's names.
- kramdown attributes (`{: .note }`, `{: data-title="..." }`) become GitHub alerts, raw HTML classes and the code fence's info string.
- Front matter becomes `pages:` in `.rdocpress.yml`, or directives in `.rdoc` files.
