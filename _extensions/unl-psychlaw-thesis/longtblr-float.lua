-- longtblr-float.lua: PDF page-breaking tables (longtblr) taken out of Quarto's table float.

local latex = FORMAT:match('latex') ~= nil
if not latex then return {} end

local LONG = '\\begin{longtblr}'
local MARK = '%% LONGTBLR-TABLE-BODY %%'
local NOTE_ABOVESEP = '5pt'

local function raw_latex(b)
  return b.t == 'RawBlock' and (b.format == 'latex' or b.format == 'tex' or b.format == 'latex-merge')
end

local function group_at(s, open_at)
  local depth = 0
  for i = open_at, #s do
    local c = s:sub(i, i)
    if c == '{' then
      depth = depth + 1
    elseif c == '}' then
      depth = depth - 1
      if depth == 0 then return s:sub(open_at + 1, i - 1), i end
    end
  end
  return nil
end

local function trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end

local function convert(div)
  local n = #div.content
  if n < 3 then return nil end
  local first, last = div.content[1], div.content[n]
  if not (raw_latex(first) and first.text:match('^%s*\\begin{table}')) then return nil end
  if not (raw_latex(last) and last.text:match('\\end{table}')) then return nil end
  local tbl, count = nil, 0
  div:walk({RawBlock = function(b)
    if raw_latex(b) and b.text:find(LONG, 1, true) then tbl = b; count = count + 1 end
  end})
  if count ~= 1 then return nil end

  local body = pandoc.Blocks({})
  for i = 2, n - 1 do body:insert(div.content[i]) end
  body = body:walk({RawBlock = function(b)
    if raw_latex(b) and b.text:find(LONG, 1, true) then return pandoc.RawBlock('latex', MARK) end
  end})
  local text = pandoc.write(pandoc.Pandoc(body), 'latex')

  local cap_at = text:find('\\caption', 1, true)
  if not cap_at then return nil end
  local brace = text:find('{', cap_at, true)
  if not brace then return nil end
  local caption, cap_end = group_at(text, brace)
  if not caption then return nil end
  if text:sub(cap_at + 8, brace - 1):match('%S') then return nil end
  local label
  caption = caption:gsub('{?\\label{([^}]*)}}?', function(id) label = id; return '' end, 1)
  caption = trim(caption)
  caption = caption:gsub('^{}', ''):gsub('{}$', '')
  caption = trim(caption)

  local rest = text:sub(1, cap_at - 1) .. text:sub(cap_end + 1)
  rest = rest:gsub(MARK:gsub('%%', '%%%%'), '', 1)
  rest = rest:gsub('\\centering', ''):gsub('[{}]', '')
  rest = rest:gsub('%%[^\n]*', '')
  if rest:match('%S') then
    io.stderr:write('longtblr-float.lua: unexpected content beside a longtblr float' ..
      (label and (' (' .. label .. ')') or '') .. '; left as a float\n')
    return nil
  end

  local s = tbl.text
  local open_at = s:find(LONG .. '[', 1, true)
  if not open_at then return nil end
  local eol = s:find('\n', open_at, true) or #s
  local head, tail = s:sub(1, eol), s:sub(eol + 1)
  tail = tail:gsub('^(%s*)entry=none,?', '%1', 1):gsub('^(%s*)label=none,?', '%1', 1)
  tail = tail:gsub('^%s*\n', '', 1)
  local notes = {}
  tail = tail:gsub('note{([^}]*)}=', function(tag)
    return '\1NOTE' .. tag .. '\2'
  end)
  while true do
    local a, b, tag = tail:find('\1NOTE([^\2]*)\2{', 1)
    if not a then break end
    local text, e = group_at(tail, b)
    if not text then break end
    local after = tail:sub(e + 1):match('^,?')
    tail = tail:sub(1, a - 1) .. tail:sub(e + 1 + #after)
    notes[#notes + 1] = {tag = tag, text = text}
  end
  tail = tail:gsub('\n%s*\n', '\n'):gsub('^%s*\n', '')
  if #notes > 0 then
    local last_rule = 0
    for r in tail:gmatch('hline{(%d+)}=') do
      r = tonumber(r)
      if r > last_rule then last_rule = r end
    end
    local inner_close = tail:find('%% tabularray inner close', 1, true)
    local first_row = inner_close and tail:match('\n([^\n]*)', inner_close) or ''
    local ncol = 1
    local prev = ''
    for i = 1, #first_row do
      local ch = first_row:sub(i, i)
      if ch == '&' and prev ~= '\\' then ncol = ncol + 1 end
      prev = ch
    end
    local colsep = tail:match('colsep=([%d%.]+)pt')
    local gap = colsep and (2 * tonumber(colsep)) or 12
    if last_rule > 0 and ncol > 1 then
      local rowkeys = ''
      local rows = ''
      for k, nt in ipairs(notes) do
        local r = last_rule + k - 1
        rowkeys = rowkeys .. 'row{' .. r .. '}={abovesep=' .. (k == 1 and NOTE_ABOVESEP or '0pt') .. ',belowsep=0pt},\n'
        local tagbox = nt.tag ~= '' and ('\\textsuperscript{' .. nt.tag .. '}') or ''
        rows = rows .. '\\SetCell[c=' .. ncol .. ']{halign=l,wd=\\dimexpr\\linewidth-' .. gap .. 'pt\\relax}{\\hangindent=0.7em\\hangafter=1\\hbox to 0.7em{' .. tagbox .. '\\hfil}' .. nt.text .. '} \\\\\n'
      end
      tail = tail:gsub('(%% tabularray inner open[^\n]*\n)', function(s) return s .. rowkeys end, 1)
      tail = tail:gsub('\\end{longtblr}', function() return rows .. '\\end{longtblr}' end, 1)
    else
      io.stderr:write('longtblr-float.lua: could not place the Note as a row' ..
        (label and (' (' .. label .. ')') or '') .. '; left as a float\n')
      return nil
    end
  end
  local keys = 'caption={' .. caption .. '},'
  if label and label ~= '' then keys = keys .. 'label={' .. label .. '},' end
  local pre = '\\begingroup\\ifdefined\\setstretch\\setstretch{1}\\selectfont\\fi'
  local post = '\\endgroup\\suppressfloats[t]'
  tbl = pandoc.RawBlock('latex', pre .. '\n' .. head .. keys .. '\n' .. tail .. '\n' .. post)
  return pandoc.Blocks({tbl})
end

return {{Div = function(div)
  if not div.classes:includes('quarto-scaffold') then return nil end
  local out = convert(div)
  if out then return out end
end}}
