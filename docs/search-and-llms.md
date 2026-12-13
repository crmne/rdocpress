# Search and llms.txt

## Search

The search box finds guides by their headings and text, and classes and methods by name. The index is built with the site and searched in the browser, so it needs no server and works from `file://` too. Press `/` or `Ctrl K` to open it.

## Markdown copies

Every page has a Markdown copy beside it (`chat/` has `chat.md`), and two buttons: Copy page puts that Markdown on the clipboard, and View as Markdown opens it. Turn them off for a page with `copy_page: false`. The copies are marked `nofollow` and kept out of search engines by `robots.txt`.

## llms.txt

RDocPress writes `llms.txt`, the index language models read: your pages in sidebar order, each with its description and a link.

```yaml title=".rdocpress.yml"
llms:
  title: My Project Documentation
  description: Developer documentation for My Project.
  full: true                    # llms-full.txt beside llms.txt
  intro: docs/llms_intro.md     # after the title; {version} is the version documented
  markdown_links: true          # link each page's .md copy
  details: Also see the changelog on GitHub.
```

`llms-full.txt` holds every page's full text. `llms.areas` splits it into one `llms-<id>.txt` per area:

```yaml
llms:
  areas:
    - id: guides
      title: Guides
      description: How to use My Project.
      collections: [guide]
    - id: api
      title: API reference
      description: Every public class and method.
      collections: [api]
```

Each area has an `id`, `title`, `description`, and the `pages` (file names) and `collections` (a sidebar group's `collection`, `api` for the API reference) it holds. A page's `llms_area` setting picks its area, and `llms: false` keeps it out.
