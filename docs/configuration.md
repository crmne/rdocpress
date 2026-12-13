# Configuration

RDocPress reads its settings from `.rdocpress.yml` in the directory you build from, or from the file given with `--rdocpress-config FILE`. Everything sits in that one file: the site's details, its navigation and sidebar, its look, and each page's own settings.

## Page settings

RDoc's Markdown has no front matter, so each page's settings go under `pages:`, keyed by its file:

```yaml title=".rdocpress.yml"
pages:
  docs/index.md:
    layout: home
    hero:
      name: My Project
      text: Does ==one thing== well
      install: gem install my_project
      actions: [{ text: Get started, link: docs/getting-started.md }]
    features:
      - { title: Fast, details: Answers in a millisecond. }
  docs/guides/auth.md:
    description: Authenticate API requests with scoped access tokens.
    permalink: /auth/
```

Most pages need no entry: the title comes from the page's first heading and the description from its first paragraph.

## Site

```yaml
title: My Project
description: A gem that does one thing well.
url: https://my-project.dev     # canonical links, sitemap.xml, robots.txt
repository: me/my_project       # Star button, edit and source links
lang: en-US
```

## Navigation and sidebar

```yaml
navigation:
  - title: Guide
    url: docs/getting-started.md
    collections: [guide]        # highlighted on guide pages
  - title: API
    url: MyProject.html
    collections: [api]
nav_cta: { text: Get started, url: docs/getting-started.md }

social_links:
  - icon: discord
    url: https://discord.gg/example

sidebar:
  - title: Guide
    collection: guide           # the nav section its pages belong to
    pages:
      - README.md
      - page: docs/agents.md
        children: [docs/durable-agents.md]
  - title: API Reference
    api: true                   # or a list of class names
    collapsed: true
```

RDoc has no collections, so a sidebar group's `collection` names the nav section its pages belong to, and `pages` lists them by file in order. `children` nests pages under one another. Without `sidebar`, RDocPress makes two groups: a Guide with every page, then the API Reference.

## Look

```yaml
branding:
  logo:
    default: images/logo.svg    # paths inside the docs' static files
    dark: images/logo-dark.svg
  site_title: false             # the logo alone
  favicon: { svg: images/logo.svg, apple_touch_icon: images/apple.png }

tokens:                         # VitePress CSS variables
  light: { --vp-c-brand-1: "#B30000" }
  dark: { --vp-c-brand-1: "#ED3434" }
typography: { body_font_family: "'Inter', sans-serif" }
syntax: { light_theme: github, dark_theme: github.dark }
```

[Customizing](customizing.md) covers stylesheets, scripts, fonts and replacing templates.

## Buttons and footer

```yaml
github_star: { text: Star, show_count: true }
github_sponsor: { user: me, text: Sponsor }
gem_downloads: { name: my_project, show_count: true }
edit_link: { text: Edit this page }
last_updated: { text: Last updated, format: "%-d %b %Y" }
footer:
  message: Released under the MIT License.
  built_with: true              # "Docs built with rdocpress"
analytics: { plausible: https://plausible.io/js/pa-XXXXXXXX.js }
```

## rdoc's own settings

What rdoc documents and how belongs in `.rdoc_options`, which both `rdoc` and `rdocpress build` read:

```yaml title=".rdoc_options"
main_page: docs/index.md
static_path: [docs/public]          # copied into the site root
exclude: [docs/public/]
autolink_excluded_words: [MyProject] # names not linked in prose
```

## Coming from Jekyll

RDocPress's settings are the [Jekyll VitePress Theme's](https://jekyll-vitepress.dev/configuration-reference/), under the same names, so a site built with it moves by pasting its `jekyll_vitepress:` block into `.rdocpress.yml` (as it is, or one level up) and its data files under their names: `navigation`, `sidebar`, `social_links`, `versions`. [Jekyll VitePress parity](jekyll-vitepress-parity.md) lists every setting and where RDocPress stands on it.
