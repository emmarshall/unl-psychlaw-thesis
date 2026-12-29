-- unl-appendix-layout.lua: appendix float barriers (PDF) and instrument-list styles (Word).

local is_docx = FORMAT:match('docx') ~= nil
local is_latex = FORMAT:match('latex') ~= nil or FORMAT:match('pdf') ~= nil

local SCOPE_CLASS = 'unl-instrument-lists'
local counts = { barriers = 0, lists = 0, list_paras = 0, labels = 0, groups = 0, group_paras = 0 }

local function styled(style, blocks)
  return pandoc.Div(blocks, pandoc.Attr('', {}, { ['custom-style'] = style }))
end

local function is_list(b)
  return b and (b.t == 'BulletList' or b.t == 'OrderedList' or b.t == 'DefinitionList')
end

local function ends_in_list_or_header(b)
  if not b then return false end
  if b.t == 'Header' or is_list(b) then return true end
  if b.t == 'Div' and #b.content > 0 then return ends_in_list_or_header(b.content[#b.content]) end
  return false
end

local function keep_para_style(prev)
  return ends_in_list_or_header(prev) and 'Appendix Keep First' or 'Appendix Keep Body'
end

local function restyle_list(list, style_for, last_in_group)
  local items = list.content
  for i, item in ipairs(items) do
    local out = {}
    for j, b in ipairs(item) do
      if b.t == 'Plain' or b.t == 'Para' then
        local final = last_in_group and i == #items and j == #item
        table.insert(out, styled(style_for(final), { pandoc.Para(b.content) }))
        counts.list_paras = counts.list_paras + 1
      else
        table.insert(out, b)
      end
    end
    items[i] = out
  end
  list.content = items
  counts.lists = counts.lists + 1
  return list
end

local function plain_list_style() return 'Appendix List' end

local function group_blocks(div, prev)
  local out = {}
  local n = #div.content
  local before = prev
  for k, b in ipairs(div.content) do
    local last = (k == n)
    if b.t == 'Para' or b.t == 'Plain' then
      table.insert(out, styled(last and 'Appendix List' or keep_para_style(before), { pandoc.Para(b.content) }))
      counts.group_paras = counts.group_paras + 1
    elseif b.t == 'BulletList' or b.t == 'OrderedList' then
      table.insert(out, restyle_list(b, function(final) return final and 'Appendix List' or 'Appendix List Keep' end, last))
    else
      table.insert(out, b)
    end
    before = b
  end
  counts.groups = counts.groups + 1
  return out
end

local function docx_blocks(blocks)
  local out = {}
  local in_scope = false
  local prev = nil
  for _, b in ipairs(blocks) do
    if b.t == 'Header' and b.level == 1 then
      in_scope = b.classes:includes(SCOPE_CLASS)
    end
    if b.t == 'Div' and b.classes:includes('unl-keep-label') then
      local inner = {}
      for _, c in ipairs(b.content) do
        if c.t == 'Para' or c.t == 'Plain' then
          table.insert(inner, styled(keep_para_style(prev), { pandoc.Para(c.content) }))
          counts.labels = counts.labels + 1
        else
          table.insert(inner, c)
        end
      end
      for _, c in ipairs(inner) do table.insert(out, c) end
    elseif b.t == 'Div' and b.classes:includes('unl-keep-group') then
      for _, c in ipairs(group_blocks(b, prev)) do table.insert(out, c) end
    elseif in_scope and (b.t == 'BulletList' or b.t == 'OrderedList') then
      table.insert(out, restyle_list(b, plain_list_style, false))
    else
      table.insert(out, b)
    end
    prev = b
  end
  return out
end

local function unwrap_markers(blocks)
  local out = {}
  for _, b in ipairs(blocks) do
    if b.t == 'Div' and (b.classes:includes('unl-keep-label') or b.classes:includes('unl-keep-group')) then
      for _, c in ipairs(b.content) do table.insert(out, c) end
    else
      table.insert(out, b)
    end
  end
  return out
end

return {
  {
    Div = function(div)
      if div.classes:includes('unl-float-barrier') then
        counts.barriers = counts.barriers + 1
        if is_latex then return pandoc.RawBlock('latex', '\\unlfloatbarrier') end
        return {}
      end
    end,
  },
  {
    Blocks = function(blocks)
      if is_docx then return pandoc.Blocks(docx_blocks(blocks)) end
      return pandoc.Blocks(unwrap_markers(blocks))
    end,
  },
  {
    Header = function(h)
      if h.classes:includes(SCOPE_CLASS) then
        h.classes = h.classes:filter(function(c) return c ~= SCOPE_CLASS end)
        return h
      end
    end,
  },
  {
    Pandoc = function(doc)
      io.stderr:write(string.format('unl-appendix-layout.lua: %d float barriers; %d appendix lists (%d paragraphs); %d keep labels; %d keep groups (%d stem paragraphs)\n',
        counts.barriers, counts.lists, counts.list_paras, counts.labels, counts.groups, counts.group_paras))
      return nil
    end,
  },
}
