# API reference

RDoc documents your code from its comments. rdocpress lays each class and module out as a page in the theme's style, with:

- a badge for the kind, class or module, and one on each attribute for read and write access;
- the superclass, included and extended modules, each linked;
- constants, attributes, class methods and instance methods, each with its own anchor in the outline;
- RBS signatures, from inline `#:` comments or `sig/` files;
- each method's source, collapsible, with linked names and a link to the line on GitHub when `repository` is set.

[Rdocpress::Config](rdoc-ref:Rdocpress::Config) is one of this site's own.

## In the sidebar

An `api: true` group lists every documented class and module, nested by namespace:

```yaml title=".rdocpress.yml"
sidebar:
  - title: API Reference
    api: true
    collapsed: true
```

Give `api` a list of class names to show only those, and their nested classes.

## What gets documented

rdoc documents the files you give it: `build.files` in `.rdocpress.yml`, or the arguments after `--`. Leave internal code out with `exclude` in `.rdoc_options`, or with RDoc's `:nodoc:` on the class or method:

```yaml title=".rdoc_options"
exclude:
  - lib/my_project/internal/
```

## Addresses

RDoc writes `MyProject::Client` to `MyProject/Client.html`. `urls.api` moves every class page, and links follow:

```yaml
urls:
  api: "api/:path"              # MyProject::Client -> /api/MyProject/Client.html
```
