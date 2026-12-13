# Writing pages

Guides are Markdown files that RDoc reads, so RDoc's Markdown is what you write. RDocPress adds the theme's code blocks, callouts and containers on top.

## Code blocks

Fenced code is highlighted with Rouge in any language Rouge knows, with a language label and a copy button. A title goes after the language:

````markdown
```ruby title="config/initializers/my_project.rb"
MyProject.configure { |config| config.api_key = ENV["API_KEY"] }
```
````

```ruby title="config/initializers/my_project.rb"
MyProject.configure { |config| config.api_key = ENV["API_KEY"] }
```

`[config/initializers/my_project.rb]` after the language works too. In Ruby examples, class and method names link to their documentation: see [Linked code](linked-code.md).

## Callouts

Callouts use GitHub's syntax:

```markdown
> [!TIP]
> Start with `rdocpress serve`.
```

> [!TIP]
> Start with `rdocpress serve`.

`NOTE`, `TIP`, `IMPORTANT`, `WARNING` and `CAUTION` are supported.

## Containers

VitePress containers work when their fences stand in paragraphs of their own:

```markdown
::: warning Optional title

Any number of paragraphs, lists or code blocks.

:::
```

::: warning Optional title

Any number of paragraphs, lists or code blocks.

:::

`info`, `note`, `tip`, `important`, `warning`, `danger`, `caution` and `details` are supported.

## HTML

HTML blocks pass through as written when RDoc knows their outer tag, such as `<div>`, `<p>`, `<table>` or `<pre>`. Wrap other HTML (`<section>`, `<article>`) in a `<div>`. A `<pre class="ruby">` in raw HTML is highlighted and linked like a fenced block, and its other classes and `data-` attributes, `data-title` included, carry over to the code block.

## Buttons

The theme's buttons go in a page as a `<div>` in a paragraph of its own, since RDoc escapes inline HTML:

```html
<div data-rdocpress="github-star"></div>
```

`github-star`, `github-sponsor`, `gem-downloads` and `download` (the hero's download tabs) are available. `data-repository`, `data-user`, `data-gem` and `data-text` set the repository, the sponsored account, the gem and the label.

## Links between pages

Link to another guide by its file, relative to the page: `[Configuration](configuration.md)`. RDocPress rewrites the link when the page moves to a nicer address (see [Page addresses](page-addresses.md)). `rdoc-ref:` links to classes and methods work as in any RDoc site.

## Page settings

A page's title comes from its first heading and its description from its first paragraph. Anything else, the settings other generators read from front matter, goes under `pages:` in `.rdocpress.yml`:

```yaml title=".rdocpress.yml"
pages:
  docs/coverage.md:
    layout: page                # full width: no sidebar or outline
    description: Which providers support what.
    llms: false                 # kept out of llms.txt
    prev: false                 # no previous link in the footer
```
