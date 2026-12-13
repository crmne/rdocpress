# SEO and sharing

Every page gets a title, a description, a canonical link, Open Graph and Twitter cards, and JSON-LD. The site gets `sitemap.xml`, with each page's last change read from Git, and `robots.txt`. Set `url` so links and the sitemap are absolute:

```yaml title=".rdocpress.yml"
url: https://my-project.dev
twitter: { username: me, card: summary_large_image }
seo:
  page_type: TechArticle
  publisher: { type: Organization, name: My Project, url: https://my-project.dev }
  software:                     # SoftwareSourceCode on the home page
    name: My Project
    repository: https://github.com/me/my_project
    language: Ruby
```

rdocpress warns during the build about pages with a missing or repeated title or description.

A page's settings override the site's: `description`, `image`, and under `seo`, `title`, `type`, `full_title`, `share_title` and `share_description`. `seo: false`, `sitemap: false` and `noindex: true` keep a page out.

## Social cards

`seo.social_cards` draws a 1200×630 link preview for every page without an image of its own, with the page's title, description, sidebar group, address and your logo, in your `tokens.light` colours:

```yaml
seo:
  social_cards:
    home_title: "My Project\n==does one thing=="
    fonts: { title: { name: Lora SemiBold, file: fonts/Lora-SemiBold.ttf } }
```

The drawing is Jekyll VitePress's own, so a site's cards look the same under both, and so are the settings (`home_title`, `logo`, `logo_height`, `colors`, `fonts`, `output`, and per page `social_card: false` or its `title`, `description` and `label`). Cards need libvips and `gem "ruby-vips"`. They are cached in `.rdocpress-cache/`, which belongs in `.gitignore`.

## IndexNow

To tell search engines about changed pages after each deploy, put an IndexNow key file (`<key>.txt` holding the key) in the site's static files and copy `.github/scripts/indexnow.rb` from rdocpress into your repository. The [publishing workflow](deployment.md) submits the changed addresses when it finds the script.
