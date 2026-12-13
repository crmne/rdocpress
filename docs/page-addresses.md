# Page addresses

RDoc names each page's file after its source: `docs/guides/chat.md` becomes `docs/guides/chat_md.html`, and `Foo::Bar` becomes `Foo/Bar.html`. With `urls` or a page's `permalink`, RDocPress writes pages elsewhere and rewrites every relative link in them, so links in your Markdown, `rdoc-ref:` links and code links all follow.

```yaml title=".rdocpress.yml"
urls:
  pages: ":name/"               # docs/guides/chat.md -> /chat/
  api: "api/:path"              # Foo::Bar -> /api/Foo/Bar.html
pages:
  docs/index.md:
    permalink: /
  docs/chat.md:
    permalink: /chat/           # its own address
```

In a pattern, `:path` is the source file or class path without its extension, and `:name` its last part. A pattern ending in `/` writes a folder with an `index.html`, linked as `chat/`. Each page's Markdown copy moves with it (`chat.md`), and so do the search index and `llms.txt`.

Folder addresses need a web server, as every static host provides: a browser opening the files from disk shows a folder listing instead. Without `urls`, pages keep RDoc's names and work from disk.

## Redirects

`redirects` and a page's `redirect_from` write a small page at each old address that sends readers on, keeping any `#anchor`:

```yaml
redirects:                      # old address: a page file, class, or URL
  api/: Foo
pages:
  docs/chat.md:
    redirect_from: [/guides/chat/]
```

## The 404 page

A page given `permalink: /404.html` is the site's 404 page. It stays out of the sidebar, the sitemap and `llms.txt`, and its links work from any address.
