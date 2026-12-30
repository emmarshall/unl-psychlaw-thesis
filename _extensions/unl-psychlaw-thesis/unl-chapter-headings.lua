-- unl-chapter-headings.lua: UNL chapter and appendix headings (Word, PDF, HTML).

local stringify = pandoc.utils.stringify

local function is_docx()
  return FORMAT:match("docx") ~= nil
end

local function is_latex()
  return FORMAT:match("latex") ~= nil
end

local in_abstract = false

local function format_header(el)
  if el.level ~= 1 then return nil end

  local text  = stringify(el.content)
  local upper = text:upper()

  if upper:match("^TITLE%s*PAGE$") then
    if is_docx() then
      el.content = { pandoc.Str("") }
      return el
    else
      return {}
    end
  end

  if is_latex() then
    if upper:match("^ABSTRACT$") then
      in_abstract = true
      return pandoc.RawBlock('latex', '\\clearpage\\pagestyle{empty}')
    elseif in_abstract then
      in_abstract = false
      return {pandoc.RawBlock('latex', '\\clearpage\\pagestyle{fancy}'), el}
    end
  end

  if not is_docx() then return nil end

  if upper:match("^ABSTRACT$") then
    el.content = { pandoc.Str("") }
    return el
  end

  local result = pandoc.List()
  for _, item in ipairs(el.content) do
    if item.t == "Str" then
      result:insert(pandoc.Str(item.text:upper()))
    elseif item.t == "Span" then
      local inner = pandoc.List()
      for _, sub in ipairs(item.content) do
        if sub.t == "Str" then
          inner:insert(pandoc.Str(sub.text:upper()))
        else
          inner:insert(sub)
        end
      end
      result:insert(pandoc.Span(inner, item.attr))
    else
      result:insert(item)
    end
  end
  el.content = result
  return el
end

return { { Header = format_header } }
