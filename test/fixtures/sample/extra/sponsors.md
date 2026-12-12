# Sponsors

Thanks to our <%= data.sponsors.size %> sponsors:

<% data.sponsors.each do |sponsor| -%>
- [<%= h sponsor.name %>](<%= sponsor["url"] %>)
<% end -%>

Led by our <%= data.people.lead.title %>, for <%= site.title %> <%= site.models.default %>.

<div>
<%= include "thanks.html", name: data.sponsors.first.name, loud: true %>
</div>

```erb
<%%= render "sponsors" %>
```
