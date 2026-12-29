-- fignote.lua: PDF figure Notes flush left inside the figure float.

local latex = FORMAT:match('latex') ~= nil
if not latex then return {} end

local described = 0

local function raw_latex(b)
  return b.t == 'RawBlock' and (b.format == 'latex' or b.format == 'tex' or b.format == 'latex-merge')
end

local function figure_page_fallback(block)
  if not raw_latex(block) then return nil end
  local text, changed = block.text:gsub(
    '^(\\begin{figure})%[htb%]', '%1[htbp]')
  if changed == 0 then return nil end
  block.text = text
  return block
end

local function is_note(b)
  if b.t ~= 'Para' or #b.content == 0 then return false end
  local first = b.content[1]
  if first.t == 'RawInline' and first.text:match('^\\noindent%s*$') and b.content[2] then
    first = b.content[2]
  end
  return first.t == 'Emph' and pandoc.utils.stringify(first):match('^Note%.') ~= nil
end

local function wrap_notes(blocks)
  local out, changed = pandoc.List(), false
  for _, b in ipairs(blocks) do
    if is_note(b) then
      out:insert(pandoc.RawBlock('latex', '\\begin{flushleft}'))
      out:insert(b)
      out:insert(pandoc.RawBlock('latex', '\\end{flushleft}'))
      changed = true
    elseif b.t == 'Div' then
      local inner, ch = wrap_notes(b.content)
      if ch then b.content = inner; changed = true end
      out:insert(b)
    else
      out:insert(b)
    end
  end
  return out, changed
end

local function has_caption(b)
  if b.t ~= 'Plain' and b.t ~= 'Para' then return false end
  local found = false
  b:walk({ RawInline = function(r)
    if (r.format == 'latex' or r.format == 'tex') and r.text:match('^\\caption') then found = true end
  end })
  return found
end

local function take_notes(blocks)
  local keep, notes = pandoc.List(), pandoc.List()
  for _, b in ipairs(blocks) do
    if is_note(b) then
      notes:insert(b)
    elseif b.t == 'Div' then
      local k, nn = take_notes(b.content)
      if #nn > 0 then b.content = k; notes:extend(nn) end
      keep:insert(b)
    else
      keep:insert(b)
    end
  end
  return keep, notes
end

local function describe(div, open, close)
  if described >= 4 then return end
  described = described + 1
  local parts = {}
  for i, b in ipairs(div.content) do
    local tag = b.t
    if raw_latex(b) then tag = tag .. '<' .. b.text:sub(1, 24):gsub('\n', ' ') .. '>' end
    if b.t == 'Div' then
      local inner = {}
      for _, c in ipairs(b.content) do inner[#inner + 1] = c.t end
      tag = tag .. '[' .. table.concat(inner, ',') .. ']'
    end
    parts[#parts + 1] = tostring(i) .. ':' .. tag
  end
  io.stderr:write('fignote.lua: figure div (open ' .. tostring(open) .. ', close ' .. tostring(close) .. '): '
    .. table.concat(parts, ' ') .. '\n')
end

local function fix(div)
  local blocks = div.content
  local n = #blocks
  if n < 2 then return nil end
  local open, close
  for i = 1, n do
    local b = blocks[i]
    if raw_latex(b) then
      if not open and b.text:find('\\begin{figure}', 1, true) then open = i end
      if b.text:find('\\end{figure}', 1, true) then close = i end
    end
  end
  if not open then return nil end
  describe(div, open, close)
  if close and close == open then
    local text = blocks[open].text
    local s = text:find('\n\\emph{Note%.}') or text:find('\n\\noindent%s*\\emph{Note%.}')
    if not s then return nil end
    local capat = text:find('\\caption', 1, true)
    if capat and capat > s then
      local e = #text
      for _, stop in ipairs({ '\n\n', '\n\\caption', '\n\\end{figure}', '\n}' }) do
        local p = text:find(stop, s + 1, true)
        if p and p - 1 < e then e = p - 1 end
      end
      local note = text:sub(s + 1, e)
      local rest = text:sub(1, s) .. text:sub(e + 1)
      local endat
      local from = 1
      while true do
        local p = rest:find('\\end{figure}', from, true)
        if not p then break end
        endat = p; from = p + 1
      end
      if not endat then return nil end
      local new = rest:sub(1, endat - 1) .. '\\begin{flushleft}\n' .. note .. '\n\\end{flushleft}\n' .. rest:sub(endat)
      blocks[open] = pandoc.RawBlock(blocks[open].format, new)
      div.content = blocks
      return div
    end
    local e = #text
    for _, stop in ipairs({ '\n\n', '\n\\caption', '\n\\end{figure}', '\n}' }) do
      local p = text:find(stop, s + 1, true)
      if p and p - 1 < e then e = p - 1 end
    end
    local new = text:sub(1, s) .. '\\begin{flushleft}\n' .. text:sub(s + 1, e) .. '\n\\end{flushleft}' .. text:sub(e + 1)
    blocks[open] = pandoc.RawBlock(blocks[open].format, new)
    div.content = blocks
    return div
  end
  if not (close and open < close) then return nil end
  local cap
  for i = open + 1, close - 1 do
    if has_caption(blocks[i]) then cap = i end
  end
  if cap then
    local before = pandoc.List()
    for i = open + 1, cap - 1 do before:insert(blocks[i]) end
    local kept, notes = take_notes(before)
    if #notes > 0 then
      local out = pandoc.List()
      for i = 1, open do out:insert(blocks[i]) end
      out:extend(kept)
      out:insert(blocks[cap])
      out:insert(pandoc.RawBlock('latex', '\\begin{flushleft}'))
      out:extend(notes)
      out:insert(pandoc.RawBlock('latex', '\\end{flushleft}'))
      for i = cap + 1, n do out:insert(blocks[i]) end
      div.content = out
      return div
    end
  end
  local region = pandoc.List()
  for i = open + 1, close - 1 do region:insert(blocks[i]) end
  local wrapped, changed = wrap_notes(region)
  if not changed then return nil end
  local out = pandoc.List()
  for i = 1, open do out:insert(blocks[i]) end
  for _, b in ipairs(wrapped) do out:insert(b) end
  for i = close, n do out:insert(blocks[i]) end
  div.content = out
  return div
end

return {{ RawBlock = figure_page_fallback }, { Div = fix }}
