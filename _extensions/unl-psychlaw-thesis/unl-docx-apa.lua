-- unl-docx-apa.lua: Word APA run-in Level 4-5 headings.

if not (FORMAT and FORMAT:match('docx')) then return {} end

local stringify = pandoc.utils.stringify

local function xml_escape(text)
  return (text:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'))
end

local function run_text(text, bold, italic)
  local p = (bold and '<w:b/>' or '') .. (italic and '<w:i/>' or '')
  return '<w:r>' .. (p ~= '' and ('<w:rPr>' .. p .. '</w:rPr>') or '')
    .. '<w:t xml:space="preserve">' .. xml_escape(text) .. '</w:t></w:r>'
end

local function runs(inlines, bold, italic)
  local out = {}
  for _, inline in ipairs(inlines) do
    if inline.t == 'Str' then
      out[#out + 1] = run_text(inline.text, bold, italic)
    elseif inline.t == 'Quoted' then
      local open, close = '\u{201C}', '\u{201D}'
      if inline.quotetype == 'SingleQuote' then open, close = '\u{2018}', '\u{2019}' end
      out[#out + 1] = run_text(open, bold, italic) .. runs(inline.content, bold, italic) .. run_text(close, bold, italic)
    elseif inline.t == 'Space' or inline.t == 'SoftBreak' then
      out[#out + 1] = '<w:r><w:t xml:space="preserve"> </w:t></w:r>'
    elseif inline.t == 'Strong' then
      out[#out + 1] = runs(inline.content, true, italic)
    elseif inline.t == 'Emph' then
      out[#out + 1] = runs(inline.content, bold, true)
    elseif inline.content then
      out[#out + 1] = runs(inline.content, bold, italic)
    else
      out[#out + 1] = '<w:r><w:t xml:space="preserve">' .. xml_escape(stringify(inline)) .. '</w:t></w:r>'
    end
  end
  return table.concat(out)
end

local function bookmark_name(identifier)
  local first = identifier:sub(1, 1)
  local letter = first:match('%a') ~= nil or first:byte() >= 128
  if letter and (utf8.len(identifier) or #identifier) <= 40 then return identifier end
  return 'X' .. pandoc.utils.sha1(identifier):sub(2)
end

local plain = { Str = true, Space = true, SoftBreak = true, Strong = true, Emph = true, Quoted = true, Span = true }
local function simple(inlines)
  for _, inline in ipairs(inlines) do
    if not plain[inline.t] then return false end
    if inline.content and not simple(inline.content) then return false end
  end
  return true
end

local bookmark = 91000
local count = 0

local function run_in(header)
  local before, after = '', ''
  if header.identifier ~= '' then
    bookmark = bookmark + 1
    before = '<w:bookmarkStart w:id="' .. bookmark .. '" w:name="' .. xml_escape(bookmark_name(header.identifier)) .. '"/>'
    after = '<w:bookmarkEnd w:id="' .. bookmark .. '"/>'
  end
  count = count + 1
  return pandoc.RawBlock('openxml', '<w:p><w:pPr><w:pStyle w:val="Heading' .. header.level
    .. '"/><w:rPr><w:vanish/><w:specVanish/></w:rPr></w:pPr>' .. before
    .. runs(header.content, false, false) .. after
    .. '<w:r><w:t xml:space="preserve"> </w:t></w:r></w:p>')
end

local function is_empty_div(b)
  return b.t == 'Div' and #b.content == 0
end

local function fix(blocks)
  local changed = false
  for i, b in ipairs(blocks) do
    if b.t == 'Header' and (b.level == 4 or b.level == 5) then
      local j = i + 1
      while blocks[j] and is_empty_div(blocks[j]) do j = j + 1 end
      local nxt = blocks[j]
      if nxt and nxt.t == 'Para' and simple(b.content) then
        blocks[i] = run_in(b)
        blocks[j] = pandoc.Div({ nxt }, pandoc.Attr('', {}, { ['custom-style'] = 'Body Text' }))
        changed = true
      end
    end
  end
  if changed then return blocks end
end

return {
  { Blocks = fix },
  {
    Pandoc = function()
      io.stderr:write(string.format('unl-docx-apa.lua: %d level 4-5 headings run in\n', count))
      return nil
    end,
  },
}
