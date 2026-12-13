# Command line

```sh
rdocpress build [options] [-- files and rdoc options]
rdocpress serve [options] [-- files and rdoc options]
```

`build` builds the site with rdoc, and every version of it configured under `versions` in `.rdocpress.yml`. `serve` builds it, serves it, and builds the checkout's version again as files change.

| Option | Meaning |
|---|---|
| `-s`, `--source DIR` | the folder holding `.rdocpress.yml` (default: `.`) |
| `-d`, `--destination DIR` | where the site goes (default: `.rdoc_options`' `op_dir`, or `_site`) |
| `-b`, `--baseurl URL` | the base URL the site is served under, such as `/repo` (default: `$BASE`) |
| `-H`, `--host HOST` | the host `serve` listens on (default: `127.0.0.1`) |
| `-P`, `--port PORT` | the port `serve` listens on (default: `4000`) |

Everything after `--` goes to rdoc: the files to document and any rdoc option. With `build.files` in `.rdocpress.yml`, no files are needed.

## With rdoc

RDocPress is an RDoc generator, so `rdoc` builds a single version with it:

```sh
rdoc -f rdocpress --main README.md README.md docs lib
```

rdoc takes `--rdocpress-config FILE` to read settings from another file than `.rdocpress.yml`.

## Environment

| Variable | Effect |
|---|---|
| `GITHUB_TOKEN` | lets the build read the GitHub star count without the anonymous rate limit |
| `RDOCPRESS_OFFLINE` | skips network reads, such as the star count (`JEKYLL_VITEPRESS_OFFLINE` works too) |
| `BASE` | the default `--baseurl` |
