# Getting started

RDocPress is an RDoc generator. Install the gem and RDoc finds it:

```sh
gem install rdocpress
```

Or add it to your Gemfile, with `ruby-vips` if you want drawn link previews:

```ruby title="Gemfile"
gem "rdocpress"
gem "ruby-vips" # optional: social cards, needs libvips
```

## Build a first site

From your project's root:

```sh
rdocpress build -- README.md docs lib
```

Everything after `--` goes to `rdoc`: here the README, the Markdown guides in `docs/` and the code in `lib/`. The site is written to `_site/`. Open `_site/index.html` in a browser, or preview it with a server that rebuilds as you edit:

```sh
rdocpress serve -- README.md docs lib
```

`rdocpress serve` listens on http://127.0.0.1:4000.

Plain `rdoc` works too, since RDocPress registers itself as a generator:

```sh
rdoc -f rdocpress --main README.md README.md docs lib
```

## Add settings

Without settings you get a sidebar with your guides and your API, a search box and dark mode. Settings go in `.rdocpress.yml` beside your code:

```yaml title=".rdocpress.yml"
title: My Project
description: A gem that does one thing well.
url: https://my-project.dev     # canonical links, sitemap.xml, robots.txt
repository: me/my_project       # Star button, edit and source links

build:
  files: [README.md, docs, lib] # what rdoc documents

navigation:
  - title: Guide
    url: docs/getting-started.md
    collections: [guide]
  - title: API
    url: MyProject.html
    collections: [api]

sidebar:
  - title: Guide
    collection: guide
    pages:
      - README.md
      - docs/getting-started.md
      - docs/configuration.md
  - title: API Reference
    api: true
    collapsed: true
```

With `build.files` set, `rdocpress build` needs no arguments. [Configuration](configuration.md) goes through the rest.

rdoc's own settings belong in `.rdoc_options`, which `rdocpress build` reads too:

```yaml title=".rdoc_options"
main_page: README.md
static_path: [docs/public]          # copied into the site root
autolink_excluded_words: [MyProject]
```

## Publish on GitHub Pages

RDocPress ships a reusable workflow that builds the site and deploys it to GitHub Pages. Call it from your repository:

```yaml title=".github/workflows/docs.yml"
name: Docs

on:
  push:
    branches: [main]
  release:
    types: [published]
  workflow_dispatch:

permissions:
  contents: read
  pages: write
  id-token: write

concurrency:
  group: pages
  cancel-in-progress: false

jobs:
  docs:
    uses: crmne/rdocpress/.github/workflows/publish-docs.yml@v0
```

Then set the repository's Pages source to GitHub Actions (Settings, Pages). [Deployment](deployment.md) covers the workflow's inputs, custom domains and other hosts.
