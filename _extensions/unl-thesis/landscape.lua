-- landscape.lua: landscape pages in the PDF and Word files (post-render).

local latex = FORMAT:match('latex') ~= nil
local docx = FORMAT:match('docx') ~= nil
if not (latex or docx) then return {} end

local base_section, portrait_width, landscape_width, landscape_height

local function read_word_layout()
  local path = PANDOC_WRITER_OPTIONS.reference_doc
    or pandoc.path.join({pandoc.path.directory(PANDOC_SCRIPT_FILE), 'reference.docx'})
  local file = assert(io.open(path, 'rb'), 'Cannot read landscape reference DOCX: ' .. path)
  local archive = pandoc.zip.Archive(file:read('*a'))
  file:close()
  local xml
  for _, entry in ipairs(archive.entries) do
    if entry.path == 'word/document.xml' then xml = entry:contents() end
  end
  assert(xml, 'Reference DOCX has no word/document.xml')
  for section in xml:gmatch('<w:sectPr[^>]*>(.-)</w:sectPr>') do base_section = section end
  assert(base_section, 'Reference DOCX has no section properties')
  local size = assert(base_section:match('<w:pgSz%s[^>]*/>'), 'Reference DOCX has no page size')
  local margin = assert(base_section:match('<w:pgMar%s[^>]*/>'), 'Reference DOCX has no margins')
  local function number(tag, key)
    return assert(tonumber(tag:match('w:' .. key .. '="(%d+)"')), 'Missing Word page setting: ' .. key)
  end
  local w, h = number(size, 'w'), number(size, 'h')
  assert(w < h, 'Landscape blocks require a portrait reference DOCX')
  local left, right = number(margin, 'left'), number(margin, 'right')
  local gutter = tonumber(margin:match('w:gutter="(%d+)"')) or 0
  portrait_width = (w - left - right - gutter) / 1440
  landscape_width = (h - left - right - gutter) / 1440
  landscape_height = (w - number(margin, 'top') - number(margin, 'bottom')) / 1440 - 1
  assert(portrait_width > 0 and landscape_width > 0 and landscape_height > 0,
    'Reference DOCX margins leave no landscape content area')
  local function section(landscape)
    local props = base_section:gsub('<w:type[^>]*/>', '')
    props = props:gsub('<w:titlePg[^>]*/>', '')
    props = props:gsub('(<w:pgNumType[^>]-)%s+w:start="[^"]*"', '%1')
    props = props:gsub('<w:pgSz%s[^>]*/>', string.format(
      '<w:type w:val="nextPage"/><w:pgSz w:w="%d" w:h="%d" w:orient="%s"/>',
      landscape and h or w, landscape and w or h, landscape and 'landscape' or 'portrait'))
    return pandoc.RawBlock('openxml', '<w:p><w:pPr>' ..
      '<w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/>' ..
      '<w:sectPr>' .. props .. '</w:sectPr></w:pPr></w:p>')
  end
  return section(false), section(true)
end

local function inches(value, basis)
  if not value then return nil end
  local n, unit = value:match('^([%d%.]+)%s*(%%?%a*)$')
  n = tonumber(n)
  if not n then error('Unsupported landscape image dimension: ' .. value) end
  local scale = {['in']=1, cm=1/2.54, mm=1/25.4, pt=1/72,
    px=1/(PANDOC_WRITER_OPTIONS.dpi or 96), ['']=1/(PANDOC_WRITER_OPTIONS.dpi or 96)}
  if unit == '%' then return n * basis / 100 end
  assert(scale[unit], 'Unsupported landscape image unit: ' .. unit)
  return n * scale[unit]
end

local function word_image(image)
  local _, data = pandoc.mediabag.fetch(image.src)
  local size = pandoc.image.size(data, PANDOC_WRITER_OPTIONS)
  local ratio = (size.height / size.dpi_vert) / (size.width / size.dpi_horz)
  local width = inches(image.attributes.width, landscape_width) or landscape_width
  local height = inches(image.attributes.height, landscape_height)
  if height then width = math.min(width, height / ratio) end
  width = math.min(width, landscape_width, landscape_height / ratio)
  image.attributes.width = string.format('%.8f%%', 100 * landscape_width / portrait_width)
  image.attributes.height = string.format('%.8fin', width * ratio)
  return image
end

local function word_table(tbl)
  local sum = 0
  for _, spec in ipairs(tbl.colspecs) do sum = sum + (spec[2] or 0) end
  for _, spec in ipairs(tbl.colspecs) do
    spec[2] = sum > 0 and (spec[2] or 0) / sum or 1 / #tbl.colspecs
  end
  return tbl
end

local function marked(div)
  return div.t == 'Div' and (div.classes:includes('unl-landscape') or div.classes:includes('landscape'))
end

local function unmark(div)
  div.classes = div.classes:filter(function(c) return c ~= 'landscape' and c ~= 'unl-landscape' end)
  return div
end

local function landscape_document(doc)
  local found = false
  local portrait_end, landscape_end
  doc = doc:walk({Blocks=function(blocks)
    local result = pandoc.List()
    for _, block in ipairs(blocks) do
      local previous = result[#result]
      if marked(block) and previous and marked(previous) then
        previous.content:insert(unmark(block))
      else result:insert(block) end
    end
    return result
  end})
  doc = doc:walk({traverse='topdown', Div=function(div)
    if not marked(div) then return nil end
    if #div.content == 0 then return div.content, false end
    div = div:walk({Div=function(child)
      if marked(child) then return unmark(child) end
    end})
    found = true
    local first, last
    if latex then
      first = pandoc.RawBlock('latex', '\\begin{landscape}\n\\setlength{\\textwidth}{\\linewidth}\n\\setlength{\\columnwidth}{\\linewidth}')
      last = pandoc.RawBlock('latex', '\\end{landscape}')
    else
      if not portrait_end then portrait_end, landscape_end = read_word_layout() end
      first, last = portrait_end, landscape_end
      div = div:walk({Image=word_image, Table=word_table})
    end
    div = unmark(div)
    return {first, div, last}, false
  end})
  if found and latex then
    local includes = doc.meta['header-includes']
    if not includes then includes = pandoc.MetaList({})
    elseif pandoc.utils.type(includes) ~= 'List' then includes = pandoc.MetaList({includes}) end
    includes:insert(pandoc.MetaBlocks({pandoc.RawBlock('latex', '\\usepackage{lscape}')}))
    doc.meta['header-includes'] = includes
  end
  return doc
end

return {{Pandoc=landscape_document}}
