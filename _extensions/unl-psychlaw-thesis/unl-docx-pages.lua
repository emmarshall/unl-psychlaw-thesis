-- unl-docx-pages.lua: Word page numbering as in the PDF (section breaks).

if not (FORMAT and FORMAT:match('docx')) then return {} end

local stringify = pandoc.utils.stringify

local function strip(props, name)
  props = props:gsub('<w:' .. name .. '/>', '')
  props = props:gsub('<w:' .. name .. '%s[^>]-/>', '')
  props = props:gsub('<w:' .. name .. '[%s>].-</w:' .. name .. '>', '')
  return props
end

local function read_reference()
  local path = PANDOC_WRITER_OPTIONS.reference_doc
    or pandoc.path.join({pandoc.path.directory(PANDOC_SCRIPT_FILE), 'reference.docx'})
  local file = assert(io.open(path, 'rb'), 'unl-docx-pages.lua: cannot read ' .. path)
  local archive = pandoc.zip.Archive(file:read('*a'))
  file:close()
  local parts = {}
  for _, entry in ipairs(archive.entries) do parts[entry.path] = entry end
  local xml = assert(parts['word/document.xml'], 'unl-docx-pages.lua: reference DOCX has no word/document.xml'):contents()
  local section
  for s in xml:gmatch('<w:sectPr[^>]*>(.-)</w:sectPr>') do section = s end
  assert(section, 'unl-docx-pages.lua: reference DOCX has no section properties')
  local empty
  local rels = parts['word/_rels/document.xml.rels']
  for rel in (rels and rels:contents() or ''):gmatch('<Relationship%s[^>]*>') do
    local id, target = rel:match('%sId="([^"]+)"'), rel:match('%sTarget="([^"]+)"')
    if not empty and id and target and rel:find('/relationships/header"', 1, true) then
      local name = target:match('^/(.*)') or ('word/' .. target)
      local part = parts[name] and parts[name]:contents() or nil
      if part and not (part:find('<w:t[%s>]') or part:find('<w:instrText', 1, true)
          or part:find('<w:fldSimple', 1, true) or part:find('<w:drawing', 1, true)
          or part:find('<w:pict', 1, true)) then
        empty = id
      end
    end
  end
  return section, empty
end

local AFTER_PGNUMTYPE = {'cols', 'formProt', 'vAlign', 'noEndnote', 'titlePg',
  'textDirection', 'bidi', 'rtlGutter', 'docGrid', 'printerSettings', 'sectPrChange'}

local numbered_refs, unnumbered_refs, portrait

local function numbered(props, n)
  for _, name in ipairs({'headerReference', 'footerReference', 'pgNumType', 'titlePg'}) do
    props = strip(props, name)
  end
  props = n.refs .. props
  local tag = '<w:pgNumType w:fmt="' .. n.fmt .. '"'
    .. (n.start and (' w:start="' .. n.start .. '"') or '') .. '/>'
  local at
  for _, name in ipairs(AFTER_PGNUMTYPE) do
    local p = props:find('<w:' .. name .. '[%s/>]')
    if p and (not at or p < at) then at = p end
  end
  if at then return props:sub(1, at - 1) .. tag .. props:sub(at) end
  return props .. tag
end

local function init()
  local base, empty = read_reference()
  local refs = {}
  for ref in base:gmatch('<w:%a+Reference%s[^>]*/>') do refs[#refs + 1] = ref end
  numbered_refs = table.concat(refs)
  unnumbered_refs = empty and ('<w:headerReference w:type="default" r:id="' .. empty .. '"/>') or ''
  local size = assert(base:match('<w:pgSz%s[^>]*/>'), 'unl-docx-pages.lua: reference DOCX has no page size')
  local w = assert(tonumber(size:match('w:w="(%d+)"')), 'unl-docx-pages.lua: no page width')
  local h = assert(tonumber(size:match('w:h="(%d+)"')), 'unl-docx-pages.lua: no page height')
  portrait = strip(strip(base, 'type'), 'titlePg'):gsub('<w:pgSz%s[^>]*/>', function()
    return string.format('<w:type w:val="nextPage"/><w:pgSz w:w="%d" w:h="%d" w:orient="portrait"/>',
      math.min(w, h), math.max(w, h))
  end, 1)
  return empty
end

local function is_unnumbered_page(h)
  return h.identifier == 'title-page' or h.identifier == 'abstract'
    or stringify(h.content):match('^%s*$') ~= nil
end

local function is_numbered(h)
  return not h.classes:includes('unnumbered')
end

local part
local sections = 0
local arabic_ended = 0
local visible = false
local seen_main, after_done = false, false
local added, renumbered, roman_ended = 0, 0, 0
local first_roman, first_arabic

local function numbering()
  if part == 'none' then
    return {refs = unnumbered_refs, fmt = 'lowerRoman', start = sections == 0 and 1 or nil}
  elseif part == 'roman' then
    return {refs = numbered_refs, fmt = 'lowerRoman', start = sections == 0 and 1 or nil}
  end
  return {refs = numbered_refs, fmt = 'decimal', start = arabic_ended == 0 and 1 or nil}
end

local function section_ended()
  sections = sections + 1
  if part == 'arabic' then arabic_ended = arabic_ended + 1 end
  if part == 'roman' then roman_ended = roman_ended + 1 end
end

local function new_break()
  local props = numbered(portrait, numbering())
  section_ended()
  visible = false
  added = added + 1
  return pandoc.RawBlock('openxml', '<w:p><w:pPr>'
    .. '<w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/>'
    .. '<w:sectPr>' .. props .. '</w:sectPr></w:pPr></w:p>')
end

local function is_break(b)
  return b.t == 'RawBlock' and b.format == 'openxml' and b.text:find('<w:sectPr', 1, true) ~= nil
end

local function renumber(b)
  local text = b.text:gsub('<w:sectPr(%s?[^>]-)/>', function(attrs)
    if attrs ~= '' and not attrs:match('^%s') then return nil end
    return '<w:sectPr' .. attrs .. '></w:sectPr>'
  end)
  text = text:gsub('(<w:sectPr[^>]*>)(.-)(</w:sectPr>)', function(open, props, close)
    props = numbered(props, numbering())
    section_ended()
    renumbered = renumbered + 1
    return open .. props .. close
  end)
  local tail = text:match('.*</w:sectPr>(.*)$') or ''
  visible = tail:find('<w:p[%s>]') ~= nil or tail:find('<w:tbl[%s>]') ~= nil
  return pandoc.RawBlock('openxml', text)
end

local function quarto_file_marker(b)
  local i = #b.content == 1 and b.content[1]
  return i and i.t == 'RawInline' and i.format == 'html'
    and i.text:match('^<!%-%- quarto%-file%-metadata:') ~= nil
end

local function writes(b)
  if b.t == 'Para' or b.t == 'Plain' then return #b.content > 0 and not quarto_file_marker(b) end
  if b.t == 'RawBlock' then return b.format == 'openxml' and b.text:find('<w:', 1, true) ~= nil end
  return b.t ~= 'Null'
end

local function at_heading(h, out)
  if part == 'none' and not is_unnumbered_page(h) then
    if visible then out:insert(new_break()) end
    part = 'roman'
  end
  if part == 'roman' and is_numbered(h) then
    if visible then out:insert(new_break()) end
    part = 'arabic'
    first_arabic = stringify(h.content)
    seen_main = true
    return
  end
  if part == 'roman' and not first_roman then first_roman = stringify(h.content) end
  if seen_main and not after_done then
    after_done = true
    if arabic_ended == 0 and visible then out:insert(new_break()) end
  end
end

local walk

local function walk_items(items)
  local out = pandoc.List()
  for _, item in ipairs(items) do out:insert(walk(item)) end
  return out
end

walk = function(blocks)
  local out = pandoc.List()
  for _, b in ipairs(blocks) do
    if b.t == 'Header' and b.level == 1 then
      at_heading(b, out)
      out:insert(b)
      visible = true
    elseif is_break(b) then
      out:insert(renumber(b))
    elseif b.t == 'Div' or b.t == 'BlockQuote' or b.t == 'Figure' then
      b.content = walk(b.content)
      out:insert(b)
      if b.t ~= 'Div' then visible = true end
    elseif b.t == 'BulletList' or b.t == 'OrderedList' then
      b.content = walk_items(b.content)
      out:insert(b)
      visible = true
    else
      out:insert(b)
      if writes(b) then visible = true end
    end
  end
  return out
end

return {{
  Pandoc = function(doc)
    local first, any_numbered
    doc:walk({traverse = 'topdown', Header = function(h)
      if h.level ~= 1 then return nil end
      if first == nil then first = h end
      if is_numbered(h) then any_numbered = true end
    end})
    if not any_numbered then
      io.stderr:write('unl-docx-pages.lua: no numbered level-1 heading (Chapter 1); page numbers left as they were\n')
      return nil
    end
    local empty = init()
    part = is_unnumbered_page(first) and 'none' or 'roman'
    local has_none = part == 'none'
    doc.blocks = walk(doc.blocks)
    local none = has_none and ('title page and abstract unnumbered ('
      .. (empty and ('empty header ' .. empty) or 'no header') .. '); ') or ''
    local roman = roman_ended > 0 and ('roman from "' .. (first_roman or 'the start') .. '"; ') or ''
    io.stderr:write(string.format('unl-docx-pages.lua: %d section breaks added, %d landscape or other breaks '
      .. 'renumbered; %s%sarabic from 1 at "%s"\n', added, renumbered, none, roman, first_arabic or '?'))
    if arabic_ended == 0 then
      io.stderr:write('unl-docx-pages.lua: WARNING: no section break after "' .. (first_arabic or '?')
        .. '"; Word continues the count there instead of starting at 1\n')
    end
    return doc
  end,
}}
