-- unl-frontmatter.lua: Word drops the default title block (index.qmd has the UNL title page).

if not FORMAT:match 'docx' then
  return
end

return {
  {
    Meta = function(meta)
      meta.title = nil
      meta.author = nil
      meta.date = nil
      return meta
    end
  }
}
