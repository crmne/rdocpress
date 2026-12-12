# Sponsors

Thanks to our <%= data["sponsors"].size %> sponsors:

<% data["sponsors"].each do |sponsor| -%>
- [<%= h sponsor["name"] %>](<%= sponsor["url"] %>)
<% end -%>

Led by our <%= data["people"]["lead"]["title"] %>, for <%= site["title"] %>.
