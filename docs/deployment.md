# Deployment

`rdocpress build` writes a static site to `_site/` (or `--destination`), so any static host serves it. Page addresses that end in `/` need a web server, which every host provides.

## GitHub Pages

RDocPress's reusable workflow builds the site with `rdocpress build`, every version included, and deploys it to GitHub Pages:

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
    with:
      apt-packages: libvips42   # only for social cards
```

Set the repository's Pages source to GitHub Actions in Settings, Pages. The workflow's inputs:

| Input | Default | Meaning |
|---|---|---|
| `docs-directory` | `.` | the folder holding `.rdocpress.yml`, `.rdoc_options` and a Gemfile with RDocPress |
| `ruby-version` | `4.0` | the Ruby that builds the docs |
| `apt-packages` | none | Ubuntu packages the build needs, such as `libvips42` |

It builds from the default branch with every tag, so a release triggers a deploy of the whole site with the new release at the root. The project's base path on GitHub Pages is passed as `--baseurl`.

GitHub doesn't start other workflows for a release that a workflow creates with its `GITHUB_TOKEN`, so the `release` trigger only fires for releases made by hand. If a workflow publishes your releases, give it `actions: write` and start the docs build as its last step:

```yaml
- name: Publish the docs with the new release
  env:
    GH_TOKEN: ${{ github.token }}
  run: gh workflow run docs.yml --repo "$GITHUB_REPOSITORY" --ref main
```

## A custom domain

Put a `CNAME` file holding the domain in a folder listed under `static_path` in `.rdoc_options`, so it lands in the site root, and point the domain at GitHub Pages. Set `url` to the domain so canonical links and the sitemap use it.

## Other hosts

Build with the address the site is served under, and upload `_site/`:

```sh
bundle exec rdocpress build --baseurl /docs --destination _site
```
