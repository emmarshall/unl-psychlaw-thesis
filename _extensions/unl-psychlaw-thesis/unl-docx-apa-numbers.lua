-- unl-docx-apa-numbers.lua: Word tables and figures numbered through the book (Table 1, Figure 1), references updated.

if not FORMAT:match('docx') then return {} end

local map = {}
local count = { Table = 0, Figure = 0 }
local captions, references = 0, 0

local function is_caption(b)
  if (b.t ~= 'Plain' and b.t ~= 'Para') or #b.content == 0 then return false end
  local first = b.content[1]
  if first.t == 'RawInline' and first.format == 'openxml'
    and (first.text:find('ImageCaption', 1, true) or first.text:find('TableCaption', 1, true)) then return true end
  return first.t == 'Str' and (first.text == 'Table' or first.text == 'Figure')
end

local function caption_number(b)
  local kind
  for _, il in ipairs(b.content) do
    if il.t == 'Str' then
      if not kind and (il.text == 'Table' or il.text == 'Figure') then kind = il.text
      elseif kind and il.text:match('^%d+%.%d+$') then return kind, il.text
      elseif kind and not il.text:match('^[%s\u{00A0}]*$') then return nil end
    end
  end
  return nil
end

local function number_div(div)
  local id = div.identifier
  if not (id:match('^tbl%-') or id:match('^fig%-')) or map[id] then return nil end
  for _, b in ipairs(div.content) do
    if is_caption(b) then
      local kind, old = caption_number(b)
      if kind then
        count[kind] = count[kind] + 1
        map[id] = { old = old, new = tostring(count[kind]) }
      end
      break
    end
  end
  return nil
end

local function renumber(el, entry)
  local done = false
  return el:walk({
    Str = function(s)
      if not done and s.text == entry.old then done = true; s.text = entry.new; return s end
    end,
    RawInline = function(s)
      if done then return nil end
      local pattern = '(>)' .. entry.old:gsub('%.', '%%.') .. '(<)'
      local text, n = s.text:gsub(pattern, '%1' .. entry.new .. '%2', 1)
      if n > 0 then done = true; s.text = text; return s end
    end })
end

local function fix_div(div)
  local entry = map[div.identifier]
  if not entry then return nil end
  local content = div.content
  for i, b in ipairs(content) do
    if is_caption(b) then
      content[i] = renumber(b, entry); captions = captions + 1
      break
    end
  end
  div.content = content
  return div
end

local function fix_link(link)
  local id = link.target:match('#([^#]+)$')
  local entry = id and map[id]
  if not entry then return nil end
  references = references + 1
  return renumber(link, entry)
end

return {
  { traverse = 'topdown', Div = number_div },
  { Div = fix_div, Link = fix_link },
  { Pandoc = function()
    io.stderr:write(string.format('unl-docx-apa-numbers.lua: %d tables and %d figures numbered through the book; %d captions and %d references renumbered\n',
      count.Table, count.Figure, captions, references))
    return nil
  end },
}
