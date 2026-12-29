-- unl-apa.lua: APA 7 period after Level 4-5 headings; table Notes flush left (PDF, HTML).

local stringify = pandoc.utils.stringify
local latex = FORMAT:match('latex') ~= nil
local html = FORMAT:match('html') ~= nil
local periods, notes = 0, 0

local function heading(el)
  if el.level ~= 4 and el.level ~= 5 then return nil end
  local text = stringify(el.content):gsub('%s+$', '')
  if text == '' or text:match('[%.%?!]$') then return nil end
  el.content:insert(pandoc.Str('.'))
  periods = periods + 1
  return el
end

local function is_note(b)
  if b.t ~= 'Para' or #b.content == 0 then return false end
  local first = b.content[1]
  return first.t == 'Emph' and stringify(first):match('^Note%.') ~= nil
end

local function is_specific_note(b)
  if b.t ~= 'Para' or #b.content == 0 then return false end
  local first = b.content[1]
  return first.t == 'Superscript'
    or (first.t == 'Str' and (first.text:match('^%*') or first.text:match('^\u{2020}') or first.text:match('^\u{2021}')) ~= nil)
end

local function invisible(b)
  if b.t ~= 'RawBlock' then return false end
  local f = b.format
  local here = (latex and (f == 'latex' or f == 'tex')) or (html and f:match('^html') ~= nil)
  if not here then return true end
  return html and b.text:match('^%s*<!%-%-.*%-%->%s*$') ~= nil
end

local function is_empty_div(b)
  return b.t == 'Div' and #b.content == 0
end

local function is_table(b)
  if not b then return false end
  if b.t == 'Table' then return true end
  if b.t == 'FloatRefTarget' then return b.type == 'Table' end
  if b.t ~= 'Div' then return false end
  local found, raw_table, image = false, false, false
  b:walk({
    Table = function() found = true end,
    RawBlock = function(r)
      if r.text:match('\\begin{%a*tblr}') or r.text:match('<table') then raw_table = true end
    end,
    Image = function() image = true end,
  })
  return found or (raw_table and not image)
end

local function flush_left(el)
  notes = notes + 1
  if html then
    return pandoc.Div({ el }, pandoc.Attr('', { 'apa-note' }))
  end
  el.content:insert(1, pandoc.RawInline('latex', '\\noindent '))
  return el
end

local function table_notes(blocks)
  if not latex and not html then return nil end
  local out, changed, prev, in_note = pandoc.List(), false, nil, false
  for _, b in ipairs(blocks) do
    if is_note(b) and is_table(prev) then
      if latex then
        out:insert(pandoc.RawBlock('latex', '\\ifdefined\\LTpost\\ifdim\\lastskip=\\LTpost\\vskip-\\lastskip\\fi\\fi'))
      end
      out:insert(flush_left(b)); changed = true; in_note = true
    elseif in_note and is_specific_note(b) then
      out:insert(flush_left(b)); changed = true
    else
      out:insert(b)
      if not is_empty_div(b) and not invisible(b) then in_note = false end
    end
    if not is_empty_div(b) and not invisible(b) then prev = b end
  end
  if changed then return out end
end

local standalone = 0

local function runin_guard(blocks)
  if not latex then return nil end
  local out, changed = pandoc.List(), false
  for i, b in ipairs(blocks) do
    out:insert(b)
    if b.t == 'Header' and (b.level == 4 or b.level == 5) then
      local j = i + 1
      while blocks[j] and is_empty_div(blocks[j]) do j = j + 1 end
      local nxt = blocks[j]
      if not nxt or (nxt.t ~= 'Para' and nxt.t ~= 'Plain') then
        out:insert(pandoc.Para({ pandoc.RawInline('latex', '\\mbox{}') }))
        standalone = standalone + 1
        changed = true
      end
    end
  end
  if changed then return out end
end

return {
  { Header = heading },
  { Blocks = table_notes },
  { Blocks = runin_guard },
  {
    Pandoc = function()
      io.stderr:write(string.format('unl-apa.lua: %d level 4-5 headings given a period; %d table Notes flush left; %d run-in headings set on their own line\n',
        periods, notes, standalone))
      return nil
    end,
  },
}
