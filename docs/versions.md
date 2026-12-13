# Versions

`rdocpress build` builds the site, and with `versions` set, every version of it, as `jekyll-vitepress build` does:

- the newest release tag at the root;
- the checkout at `/next/`;
- the newest release of each major line under `keep`, such as `/v1/`.

```yaml title=".rdocpress.yml"
versions:
  next: true
  keep:
    - major: 1
      redirect_missing: true    # pages gone since 1.x redirect into /v1/
  overlay: [.rdocpress.yml]     # files from the checkout put into each release
  items:                        # extra entries in the version menu
    - { title: "0.x", url: /v0/ }
    - { title: Changelog, url: https://github.com/me/my_project/releases }
build:
  files: [README.md, docs, lib] # what rdoc documents
```

Each release is checked out in a Git worktree and documented by its own rdoc run, so each version's API reference matches its code. The current rdocpress builds them all, so older releases get today's design. `overlay` copies files from the checkout into each release before it builds, for settings a release predates.

Unreleased and older versions get a banner pointing to the stable docs, and `noindex` unless `seo.index_versions` is set. Releases are tags named `1.2.3` or `v1.2.3`; `tag_prefix` sets another prefix.

If the newest release has no `.rdocpress.yml`, because it was documented some other way, rdocpress builds the checkout alone at the root until a release has one.

## Build hooks

Under `build`, `before_build` and `after_build` run before and after each version's rdoc run, and `after_assemble` runs once the whole site is in place. Each is a shell command, or a list of them, run from the docs directory:

```yaml
build:
  after_build: cp data/catalog.json "$RDOCPRESS_VERSION_OUTPUT/catalog.json"
  after_assemble: bin/write-registry "$RDOCPRESS_SITE"
```

Hooks get these variables:

| Variable | Value |
|---|---|
| `RDOCPRESS_DOCS` | the docs directory |
| `RDOCPRESS_SITE` | the whole site's output |
| `RDOCPRESS_VERSION_ID` | the version's id, such as `next` or `v1` |
| `RDOCPRESS_VERSION_KIND` | `stable`, `next`, `older`, or `current` when the checkout is built alone |
| `RDOCPRESS_VERSION_REF` | the Git ref it was built from |
| `RDOCPRESS_VERSION_SOURCE` | where its code is checked out |
| `RDOCPRESS_VERSION_ROOT` | its docs directory in that checkout |
| `RDOCPRESS_VERSION_OUTPUT` | where its pages are written |
| `RDOCPRESS_VERSION_BASEURL` | its base URL, such as `/next` |
| `RDOCPRESS_VERSION_URL` | its absolute URL |

The same values come under Jekyll VitePress's `VITEPRESS_` names too, so hooks written for the theme keep working.
