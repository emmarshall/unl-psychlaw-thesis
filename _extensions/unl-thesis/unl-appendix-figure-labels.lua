-- unl-appendix-figure-labels.lua: appendix figures numbered A1, A2, B1 (APA) instead of A.1, A.2, B.1
-- in HTML and Word. Applies to figures whose label starts with fig-app, e.g. #fig-appA-materials.
-- On the website, links to these figures are resolved after this filter runs; unl-appendix-xrefs.html
-- compacts their text in the browser.

if not (FORMAT:match('html') or FORMAT:match('docx')) then return {} end

local captions, references = 0, 0

local function compact(el)
  return el:walk({
    Str = function(s)
      local text, n = s.text:gsub('%f[%w](%u)%.(%d+)', '%1%2')
      if n > 0 then s.text = text; return s end
    end,
    RawInline = function(s)
      local text, n = s.text:gsub('(>)(%u)%.(%d+)(<)', '%1%2%3%4')
      if n > 0 then s.text = text; return s end
    end,
  })
end

local function caption_block(b)
  if (b.t ~= 'Plain' and b.t ~= 'Para') or #b.content == 0 then return false end
  local first = b.content[1]
  if first.t == 'RawInline' and first.format == 'openxml'
    and first.text:find('ImageCaption', 1, true) then return true end
  return first.t == 'Str' and first.text == 'Figure'
end

local function is_app(id)
  return id ~= nil and id:match('^fig%-app') ~= nil
end

local function fix_div(div)
  if not is_app(div.identifier) then return nil end
  return div:walk({
    Para = function(b)
      if caption_block(b) then captions = captions + 1; return compact(b) end
    end,
    Plain = function(b)
      if caption_block(b) then captions = captions + 1; return compact(b) end
    end,
  })
end

local function fix_link(link)
  local id = link.target:match('#([^#]+)$')
  if not is_app(id) then return nil end
  references = references + 1
  return compact(link)
end

return {
  { Div = fix_div, Link = fix_link },
  { Pandoc = function()
    io.stderr:write(string.format('unl-appendix-figure-labels.lua: %d appendix captions; %d references\n', captions, references))
    return nil
  end },
}
