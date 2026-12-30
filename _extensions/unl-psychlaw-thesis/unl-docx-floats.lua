-- unl-docx-floats.lua: Word captions, figure widths, Notes, and the fields for the lists of tables and figures.

if not (FORMAT and FORMAT:match('docx')) then return {} end

local stringify = pandoc.utils.stringify

local CELL_ROOM = 0.25

local function read_text_width()
  local path = PANDOC_WRITER_OPTIONS.reference_doc
    or pandoc.path.join({pandoc.path.directory(PANDOC_SCRIPT_FILE), 'reference.docx'})
  local file = assert(io.open(path, 'rb'), 'unl-docx-floats.lua: cannot read ' .. path)
  local archive = pandoc.zip.Archive(file:read('*a'))
  file:close()
  local xml
  for _, entry in ipairs(archive.entries) do
    if entry.path == 'word/document.xml' then xml = entry:contents() end
  end
  assert(xml, 'unl-docx-floats.lua: reference DOCX has no word/document.xml')
  local section
  for s in xml:gmatch('<w:sectPr[^>]*>(.-)</w:sectPr>') do section = s end
  assert(section, 'unl-docx-floats.lua: reference DOCX has no section properties')
  local size = section:match('<w:pgSz%s[^>]*/>') or ''
  local margin = section:match('<w:pgMar%s[^>]*/>') or ''
  local w = tonumber(size:match('w:w="(%d+)"'))
  local left = tonumber(margin:match('w:left="(%d+)"'))
  local right = tonumber(margin:match('w:right="(%d+)"'))
  local gutter = tonumber(margin:match('w:gutter="(%d+)"')) or 0
  assert(w and left and right, 'unl-docx-floats.lua: reference DOCX has no page width or margins')
  return (w - left - right - gutter) / 1440
end

local text_width = read_text_width()
local max_width = text_width - CELL_ROOM

local function is_caption(block)
  if block.t ~= 'Para' or #block.content == 0 then return false end
  local first = block.content[1]
  return first.t == 'RawInline' and first.format == 'openxml'
    and first.text:find('"ImageCaption"', 1, true) ~= nil
end

local function is_note(block)
  if (block.t ~= 'Para' and block.t ~= 'Plain') or #block.content == 0 then return false end
  local first = block.content[1]
  return first.t == 'Emph' and stringify(first):match('^Note%.') ~= nil
end

local function is_image_para(block)
  if block.t ~= 'Para' and block.t ~= 'Plain' then return false end
  local images = 0
  for _, inline in ipairs(block.content) do
    if inline.t == 'Image' then
      images = images + 1
    elseif inline.t ~= 'Space' and inline.t ~= 'SoftBreak' then
      return false
    end
  end
  return images > 0
end

local function float_div(tbl)
  if #tbl.colspecs ~= 1 or #tbl.bodies ~= 1 then return nil end
  if #tbl.head.rows > 0 or #tbl.foot.rows > 0 then return nil end
  local body = tbl.bodies[1]
  if #body.head > 0 or #body.body ~= 1 then return nil end
  local cells = body.body[1].cells
  if #cells ~= 1 then return nil end
  local contents = cells[1].contents
  if #contents ~= 1 or contents[1].t ~= 'Div' then return nil end
  local div = contents[1]
  local prefix = div.identifier:match('^(%a+)%-')
  if prefix ~= 'fig' and prefix ~= 'tbl' then return nil end
  local n = #div.content
  local at
  if n > 0 and is_caption(div.content[1]) then
    at = 1
  elseif n > 0 and is_caption(div.content[n]) then
    at = n
  else
    return nil
  end
  return div, prefix == 'tbl' and 'Table' or 'Figure', at
end

local function styled(block, style)
  if block.t == 'Plain' then block = pandoc.Para(block.content) end
  return pandoc.Div({block}, pandoc.Attr('', {}, {{'custom-style', style}}))
end

local function seq_field(name)
  return pandoc.RawInline('openxml',
    '<w:r><w:fldChar w:fldCharType="begin" w:fldLock="true"/></w:r>'
    .. '<w:r><w:instrText xml:space="preserve"> SEQ ' .. name .. ' \\* ARABIC </w:instrText></w:r>'
    .. '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
    .. '<w:r><w:fldChar w:fldCharType="end"/></w:r>')
end

local function style_contents(blocks)
  local out = pandoc.List()
  for _, b in ipairs(blocks) do
    if is_note(b) then
      out:insert(styled(b, 'Note'))
    elseif is_image_para(b) then
      out:insert(styled(b, 'Figure Image'))
    elseif b.t == 'Div' and not b.attributes['custom-style'] then
      b.content = style_contents(b.content)
      out:insert(b)
    else
      out:insert(b)
    end
  end
  return out
end

local function take_notes(blocks)
  local keep, notes = pandoc.List(), pandoc.List()
  for _, b in ipairs(blocks) do
    if is_note(b) then
      notes:insert(b)
    elseif b.t == 'Div' and not b.attributes['custom-style'] then
      local k, nn = take_notes(b.content)
      if #nn > 0 then b.content = k; notes:extend(nn) end
      keep:insert(b)
    else
      keep:insert(b)
    end
  end
  return keep, notes
end

local counts = {Table = 0, Figure = 0, notes = 0, capped = 0, spacers = 0}

local function spacer()
  counts.spacers = counts.spacers + 1
  return pandoc.RawBlock('openxml',
    '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/>'
    .. '<w:rPr><w:sz w:val="2"/><w:szCs w:val="2"/></w:rPr></w:pPr></w:p>')
end

local function prints_nothing(b)
  return b.t == 'RawBlock' and b.format ~= 'openxml'
end

local function starts_table(b)
  return b ~= nil and (b.t == 'Table'
    or (b.t == 'RawBlock' and b.format == 'openxml' and b.text:match('^%s*<w:tbl[%s>]') ~= nil))
end

local function ends_table(b)
  return b ~= nil and (b.t == 'Table'
    or (b.t == 'RawBlock' and b.format == 'openxml' and b.text:match('</w:tbl>%s*$') ~= nil))
end

local function landscape_div(b)
  return b.t == 'Div' and (b.classes:includes('landscape') or b.classes:includes('unl-landscape'))
end

local function shown_edge(list, last)
  local n = #list
  for k = 1, n do
    local b = list[last and (n - k + 1) or k]
    if not prints_nothing(b) then
      if b.t ~= 'Div' or b.classes:includes('landscape') or b.classes:includes('unl-landscape') then
        return b
      end
      local inner = shown_edge(b.content, last)
      if inner then return inner end
    end
  end
  return nil
end

local apa_captions = 0
local function apa_caption(inlines)
  local w, nb, num, colon = inlines[2], inlines[3], inlines[4], inlines[5]
  if not (w and nb and num and colon) then return inlines end
  if w.t ~= 'Str' or nb.t ~= 'Str' or num.t ~= 'Str' or colon.t ~= 'Str' then return inlines end
  if nb.text ~= '\u{a0}' or colon.text ~= ':' then return inlines end
  local label = (w.text .. '\u{a0}' .. num.text):gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;')
  local out = pandoc.List({ inlines[1],
    pandoc.RawInline('openxml', '<w:r><w:rPr><w:b/><w:i w:val="0"/></w:rPr><w:t xml:space="preserve">'
      .. label .. ' </w:t></w:r>'),
    pandoc.LineBreak() })
  local i = 6
  if inlines[i] and inlines[i].t == 'Space' then i = i + 1 end
  for j = i, #inlines do out:insert(inlines[j]) end
  apa_captions = apa_captions + 1
  return out
end

local function fix_float(tbl)
  local div, kind, at = float_div(tbl)
  if not div then return false end
  local caption = div.content[at]
  local inlines = caption.content
  inlines[1] = seq_field(kind)
  caption.content = apa_caption(inlines)
  local rest = pandoc.List()
  for i, b in ipairs(div.content) do
    if i ~= at then rest:insert(b) end
  end
  local blocks
  if at == 1 then
    blocks = style_contents(rest)
    blocks:insert(1, styled(caption, 'Image Caption'))
  else
    local kept, notes = take_notes(rest)
    blocks = style_contents(kept)
    blocks:insert(styled(caption, 'Image Caption'))
    blocks:extend(style_contents(notes))
  end
  local tail = shown_edge(blocks, true)
  if tail and tail.t == 'RawBlock' and ends_table(tail) then blocks:insert(spacer()) end
  div.content = blocks
  local specs = tbl.colspecs
  specs[1] = {pandoc.AlignDefault, specs[1][2]}
  tbl.colspecs = specs
  local bodies = tbl.bodies
  local row = bodies[1].body[1]
  local cell = row.cells[1]
  cell.alignment = pandoc.AlignDefault
  cell.contents = {div}
  row.cells = {cell}
  bodies[1].body = {row}
  tbl.bodies = bodies
  if kind == 'Figure' then tbl.attributes['custom-style'] = 'FigureTable' end
  counts[kind] = counts[kind] + 1
  return true
end

local function is_specific_note(block)
  if (block.t ~= 'Para' and block.t ~= 'Plain') or #block.content == 0 then return false end
  local first = block.content[1]
  return first.t == 'Superscript'
    or (first.t == 'Str' and (first.text:match('^%*') or first.text:match('^\u{2020}') or first.text:match('^\u{2021}')) ~= nil)
end

local function div_prints_nothing(b)
  if b.t ~= 'Div' then return false end
  for _, x in ipairs(b.content) do
    if not (prints_nothing(x) or div_prints_nothing(x)) then return false end
  end
  return true
end

local function fix_blocks(blocks)
  local out = pandoc.List()
  local after_float, in_note = false, false
  local prev, last
  for _, b in ipairs(blocks) do
    if not prints_nothing(b) then
      local first = shown_edge({b}, false)
      local before = out[#out]
      if before and landscape_div(before) and landscape_div(b) then
        if ends_table(shown_edge(before.content, true)) and starts_table(shown_edge(b.content, false)) then
          b.content:insert(1, spacer())
        end
      elseif prev and not (last and last.t == 'Table' and b.t == 'Table')
          and ends_table(shown_edge({prev}, true)) and starts_table(first) then
        out:insert(spacer())
      end
      last = b
      if first then prev = b end
    end
    if (b.t == 'RawBlock' and b.format ~= 'openxml') or div_prints_nothing(b) then
      out:insert(b)
    elseif b.t == 'Table' and fix_float(b) then
      out:insert(b)
      after_float, in_note = true, false
    elseif after_float and is_note(b) then
      out:insert(styled(b, 'Note'))
      counts.notes = counts.notes + 1
      after_float, in_note = false, true
    elseif in_note and is_specific_note(b) then
      out:insert(styled(b, 'Note'))
      counts.notes = counts.notes + 1
    else
      out:insert(b)
      after_float, in_note = ends_table(shown_edge({b}, true)), false
    end
  end
  return out
end

local function inches(value, basis)
  if not value then return nil end
  local n, unit = value:match('^%s*([%d%.]+)%s*(%%?%a*)%s*$')
  n = tonumber(n)
  if not n then return false end
  if unit == '%' then return basis and n * basis / 100 or false end
  local dpi = PANDOC_WRITER_OPTIONS.dpi or 96
  local scale = {['in'] = 1, cm = 1 / 2.54, mm = 1 / 25.4, pt = 1 / 72, pc = 1 / 6, px = 1 / dpi, [''] = 1 / dpi}
  if not scale[unit] then return false end
  return n * scale[unit]
end

local function natural_size(image)
  local ok, _, data = pcall(pandoc.mediabag.fetch, image.src)
  if not ok or not data then return nil end
  local ok2, size = pcall(pandoc.image.size, data, PANDOC_WRITER_OPTIONS)
  if not ok2 or not size or size.width == 0 or size.height == 0 then return nil end
  return size.width / size.dpi_horz, size.height / size.dpi_vert
end

local function cap_image(image)
  local w = inches(image.attributes.width, text_width)
  local h = inches(image.attributes.height, nil)
  if w == false or h == false then return nil end
  if not w then
    local nw, nh = natural_size(image)
    if not nw then return nil end
    w = h and h * nw / nh or nw
  end
  if math.min(w, text_width) <= max_width then return nil end
  if h then
    image.attributes.height = string.format('%.4fin', h * max_width / w)
  end
  image.attributes.width = string.format('%.4fin', max_width)
  counts.capped = counts.capped + 1
  return image
end

local function is_landscape(div)
  return div.classes:includes('landscape') or div.classes:includes('unl-landscape')
end

return {
  { Blocks = fix_blocks },
  {
    traverse = 'topdown',
    Div = function(div)
      if is_landscape(div) then return div, false end
    end,
    Image = cap_image,
  },
  {
    Pandoc = function(doc)
      io.stderr:write(string.format(
        'unl-docx-floats.lua: %d table and %d figure captions given SEQ fields (%d set APA style); '
        .. '%d notes after a float styled; %d images set to %.2f in; %d paragraphs put after tables\n',
        counts.Table, counts.Figure, apa_captions, counts.notes, counts.capped, max_width, counts.spacers))
      return nil
    end,
  },
}
