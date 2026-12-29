-- unl-docx-tables.lua: Word raw OOXML tables autofit to the text width.

local function is_docx()
  return FORMAT and FORMAT:match("docx") ~= nil
end

local PANDOC_GRID = 7920
local CELL_MARGINS = 2 * 108

local portrait_limit = PANDOC_GRID - CELL_MARGINS
local landscape_limit

local function read_page()
  local path = PANDOC_WRITER_OPTIONS.reference_doc
    or pandoc.path.join({pandoc.path.directory(PANDOC_SCRIPT_FILE), 'reference.docx'})
  local file = io.open(path, 'rb')
  if not file then return nil end
  local archive = pandoc.zip.Archive(file:read('*a'))
  file:close()
  local xml
  for _, entry in ipairs(archive.entries) do
    if entry.path == 'word/document.xml' then xml = entry:contents() end
  end
  if not xml then return nil end
  local section
  for s in xml:gmatch('<w:sectPr[^>]*>(.-)</w:sectPr>') do section = s end
  if not section then return nil end
  local size = section:match('<w:pgSz%s[^>]*/>') or ''
  local margin = section:match('<w:pgMar%s[^>]*/>') or ''
  local page = {
    w = tonumber(size:match('w:w="(%d+)"')),
    h = tonumber(size:match('w:h="(%d+)"')),
    left = tonumber(margin:match('w:left="(%d+)"')),
    right = tonumber(margin:match('w:right="(%d+)"')),
    gutter = tonumber(margin:match('w:gutter="(%d+)"')) or 0,
  }
  if not (page.left and page.right) then return nil end
  return page
end

local function read_landscape_limit()
  local page = read_page()
  if not (page and page.h) then return portrait_limit end
  return page.h - page.left - page.right - page.gutter - CELL_MARGINS
end

local function read_portrait_avail()
  local page = read_page()
  if not (page and page.w) then return portrait_limit end
  return page.w - page.left - page.right - page.gutter - CELL_MARGINS
end

local function fit_grid(tbl, limit)
  local grid = tbl:match("<w:tblGrid>(.-)</w:tblGrid>")
  if not grid then return tbl, false end
  local sum = 0
  for w in grid:gmatch('<w:gridCol[^>]-w:w="(%d+)"') do sum = sum + tonumber(w) end
  if sum <= limit or sum == 0 then return tbl, false end
  local factor = limit / sum
  local function scale(w) return tostring(math.floor(tonumber(w) * factor)) end
  local new_grid = grid:gsub('(<w:gridCol[^>]-w:w=")(%d+)(")', function(a, w, b)
    return a .. scale(w) .. b
  end)
  tbl = tbl:gsub("<w:tblGrid>.-</w:tblGrid>", function()
    return "<w:tblGrid>" .. new_grid .. "</w:tblGrid>"
  end, 1)
  tbl = tbl:gsub('<w:tcW([^>]-)/>', function(attrs)
    if not attrs:find('w:type="dxa"', 1, true) then return nil end
    return '<w:tcW' .. attrs:gsub('(w:w=")(%d+)(")', function(a, w, b)
      return a .. scale(w) .. b
    end) .. '/>'
  end)
  return tbl, true
end

local EM = {}
local function ems(chars, w)
  for _, c in utf8.codes(chars) do EM[c] = w end
end
ems('0123456789bdghknopqu', 0.5)
ems(' .,', 0.25)
ems(':;ijltfI/', 0.278)
ems('()[]-', 0.333)
ems('acersvxyz', 0.444)
ems('mwABCDGHKNOQRUVXY', 0.722)
ems('EFJLPSTZ', 0.611)
ems('MW', 0.889)
ems('%', 0.833)
ems('=+<>', 0.564)
ems("'", 0.18)
EM[0x2212] = 0.564
EM[0x2013] = 0.5
EM[0x2014] = 1.0
EM[0x2018], EM[0x2019] = 0.333, 0.333
EM[0x201C], EM[0x201D] = 0.444, 0.444
EM[0x200B] = 0
local EM_DEFAULT = 0.5

local MIN_COL = 240
local INDENTS = {40, 20}
local MIN_FONT_PT = 10

local function decode(s)
  return (s:gsub('&lt;', '<'):gsub('&gt;', '>'):gsub('&quot;', '"')
    :gsub('&apos;', "'"):gsub('&amp;', '&'))
end

local function para_lines(p)
  local lines, cur, pos = {}, {}, 1
  while true do
    local s, e, name = p:find('<w:(%a+)[%s/>]', pos)
    if not s then break end
    if name == 't' then
      local close = p:find('>', s, true)
      if p:sub(close - 1, close - 1) == '/' then
        pos = close + 1
      else
        local stop = p:find('</w:t>', close + 1, true) or (#p + 1)
        cur[#cur + 1] = decode(p:sub(close + 1, stop - 1))
        pos = stop + 6
      end
    elseif name == 'br' or name == 'cr' then
      lines[#lines + 1] = table.concat(cur)
      cur = {}
      pos = e + 1
    else
      pos = e + 1
    end
  end
  lines[#lines + 1] = table.concat(cur)
  return lines
end

local function is_letter(c)
  return (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c >= 0xC0
end

local function line_ems(text)
  local cps = {}
  for _, c in utf8.codes(text) do cps[#cps + 1] = c end
  local total, piece, widest = 0, 0, 0
  for i, c in ipairs(cps) do
    local w = EM[c] or EM_DEFAULT
    total = total + w
    if c == 0x20 or c == 0x200B then
      if piece > widest then widest = piece end
      piece = 0
    else
      piece = piece + w
      if c == 0x2D and cps[i + 1] and is_letter(cps[i + 1]) then
        if piece > widest then widest = piece end
        piece = 0
      end
    end
  end
  if piece > widest then widest = piece end
  return total, widest
end

local function attr(tag, names)
  if not tag then return 0 end
  for _, n in ipairs(names) do
    local v = tag:match('w:' .. n .. '="(%-?%d+)"')
    if v then return tonumber(v) end
  end
  return 0
end

local function measure(tbl, ncols)
  local cols = {}
  for j = 1, ncols do cols[j] = {} end
  for row in tbl:gmatch('<w:tr[%s>].-</w:tr>') do
    local col = 1
    for cell in row:gmatch('<w:tc[%s>].-</w:tc>') do
      local span = tonumber(cell:match('<w:gridSpan w:val="(%d+)"')) or 1
      if span == 1 and col <= ncols then
        local mar = cell:match('<w:tcMar>(.-)</w:tcMar>') or ''
        local margins = attr(mar:match('<w:left [^>]*>') or mar:match('<w:start [^>]*>'), {'w'})
          + attr(mar:match('<w:right [^>]*>') or mar:match('<w:end [^>]*>'), {'w'})
        for p in cell:gmatch('<w:p[%s>].-</w:p>') do
          local hp = 0
          for v in p:gmatch('<w:sz w:val="(%d+)"') do hp = math.max(hp, tonumber(v)) end
          if hp == 0 then hp = 24 end
          local bold = p:find('<w:b/>', 1, true) or p:find('<w:b w:val="true"/>', 1, true)
            or p:find('<w:b w:val="1"/>', 1, true)
          local ind = p:match('<w:ind [^>]*>')
          local per_em = hp * 10 * (bold and 1.06 or 1)
          local nat, min = 0, 0
          for _, line in ipairs(para_lines(p)) do
            local t, w = line_ems(line)
            nat = math.max(nat, t * per_em)
            min = math.max(min, w * per_em)
          end
          table.insert(cols[col], {nat = nat, min = min, margins = margins,
            il = attr(ind, {'left', 'start'}), ir = attr(ind, {'right', 'end'})})
        end
      end
      col = col + span
    end
  end
  return cols
end

local function widths_at(cols, f, ind)
  local nat, min, snat, smin = {}, {}, 0, 0
  for j, cells in ipairs(cols) do
    local n, m = 0, 0
    for _, c in ipairs(cells) do
      local il = ind and math.min(c.il, ind) or c.il
      local ir = ind and math.min(c.ir, ind) or c.ir
      local pad = c.margins + il + ir
      n = math.max(n, c.nat * f + pad)
      m = math.max(m, c.min * f + pad)
    end
    m = math.max(m, MIN_COL)
    n = math.max(n, m)
    nat[j], min[j] = n, m
    snat, smin = snat + n, smin + m
  end
  return nat, min, snat, smin
end

local function base_size(tbl)
  local count, best, most = {}, 24, 0
  for v in tbl:gmatch('<w:sz w:val="(%d+)"') do
    count[v] = (count[v] or 0) + 1
    if count[v] > most then best, most = tonumber(v), count[v] end
  end
  return best
end

local sized_count, repaired_count, smaller_font = 0, 0, {}

local function allocate(nat, min, avail)
  local n = #nat
  local w, smin = {}, 0
  for j = 1, n do
    w[j] = min[j]
    smin = smin + min[j]
  end
  if smin >= avail then
    for j = 1, n do w[j] = min[j] * avail / smin end
    return w
  end
  local left = avail - smin
  local open = {}
  for j = 1, n do
    if nat[j] > min[j] then open[#open + 1] = j end
  end
  table.sort(open, function(a, b) return nat[a] - min[a] < nat[b] - min[b] end)
  local k = 1
  while k <= #open do
    local j = open[k]
    local need = nat[j] - min[j]
    if need > left / (#open - k + 1) then break end
    w[j] = nat[j]
    left = left - need
    k = k + 1
  end
  local grow = 0
  for i = k, #open do grow = grow + nat[open[i]] - min[open[i]] end
  if grow > 0 then
    for i = k, #open do
      local j = open[i]
      w[j] = w[j] + left * (nat[j] - min[j]) / grow
    end
  elseif left > 0 then
    local sum = avail - left
    for j = 1, n do w[j] = w[j] * avail / sum end
  end
  return w
end

local function write_grid(tbl, grid, w, avail, total)
  local n, sum, widest = #w, 0, 1
  local g = {}
  for j = 1, n do
    g[j] = math.floor(w[j] * total / avail)
    sum = sum + g[j]
    if g[j] > g[widest] then widest = j end
  end
  g[widest] = g[widest] + (total - sum)
  local i = 0
  local new_grid = grid:gsub('(<w:gridCol[^>]-w:w=")(%d+)(")', function(a, _, b)
    i = i + 1
    return a .. g[i] .. b
  end)
  return (tbl:gsub('<w:tblGrid>.-</w:tblGrid>', function()
    return '<w:tblGrid>' .. new_grid .. '</w:tblGrid>'
  end, 1))
end

local function grid_widths(tbl)
  local grid = tbl:match('<w:tblGrid>(.-)</w:tblGrid>')
  if not grid then return nil end
  local gw = {}
  for w in grid:gmatch('<w:gridCol[^>]-w:w="(%d+)"') do gw[#gw + 1] = tonumber(w) end
  return grid, gw
end

local function content_fit(tbl, limit, avail)
  local grid, gw = grid_widths(tbl)
  if not grid or #gw < 2 then return nil end
  local n = #gw
  for j = 2, n do
    if gw[j] ~= gw[1] then return nil end
  end
  local cols = measure(tbl, n)
  local pt = base_size(tbl) / 2
  local trials = {{1, nil}}
  local size = pt
  while size >= MIN_FONT_PT do
    for _, i in ipairs(INDENTS) do trials[#trials + 1] = {size / pt, i} end
    size = size - 0.5
  end
  local f, ind, nat, min, snat, smin
  for _, t in ipairs(trials) do
    f, ind = t[1], t[2]
    nat, min, snat, smin = widths_at(cols, f, ind)
    if smin <= avail then break end
  end
  tbl = write_grid(tbl, grid, allocate(nat, min, avail), avail, limit)
  if ind then
    tbl = tbl:gsub('<w:ind [^>]*>', function(tag)
      return (tag:gsub('(w:[a-z]+=")(%d+)(")', function(a, v, b)
        if a == 'w:left="' or a == 'w:right="' or a == 'w:start="' or a == 'w:end="' then
          return a .. math.min(tonumber(v), ind) .. b
        end
      end))
    end)
  end
  if f < 1 then
    local function scale(a, v, b)
      return a .. math.max(MIN_FONT_PT * 2, math.floor(tonumber(v) * f + 0.5)) .. b
    end
    tbl = tbl:gsub('(<w:sz w:val=")(%d+)(")', scale)
    tbl = tbl:gsub('(<w:szCs w:val=")(%d+)(")', scale)
    smaller_font[#smaller_font + 1] = string.format('%d columns at %.1f pt', n, f * pt)
  end
  sized_count = sized_count + 1
  return tbl
end

local function repair_min(tbl, limit, avail)
  local grid, gw = grid_widths(tbl)
  if not grid or #gw < 2 then return nil end
  local n, sum = #gw, 0
  for j = 1, n do sum = sum + gw[j] end
  if sum == 0 then return nil end
  local _, min, _, smin = widths_at(measure(tbl, n), 1, nil)
  if smin > avail then return nil end
  local w, need, spare = {}, 0, 0
  for j = 1, n do
    w[j] = gw[j] * avail / sum
    if w[j] < min[j] then need = need + min[j] - w[j] else spare = spare + w[j] - min[j] end
  end
  if need < 1 then return nil end
  for j = 1, n do
    if w[j] < min[j] then
      w[j] = min[j]
    else
      w[j] = w[j] - need * (w[j] - min[j]) / spare
    end
  end
  repaired_count = repaired_count + 1
  return write_grid(tbl, grid, w, avail, math.min(sum, limit))
end

local noted_count = 0

local AFTER_I = {'iCs', 'caps', 'smallCaps', 'strike', 'dstrike', 'outline', 'shadow', 'emboss',
  'imprint', 'noProof', 'snapToGrid', 'vanish', 'webHidden', 'color', 'spacing', 'w', 'kern',
  'position', 'sz', 'szCs', 'highlight', 'u', 'effect', 'bdr', 'shd', 'fitText', 'vertAlign',
  'rtl', 'cs', 'em', 'lang', 'eastAsianLayout', 'specVanish', 'oMath'}
local function italic_rpr(rpr)
  local out, n = rpr:gsub('<w:i%s[^>]*/>', '<w:i/>', 1)
  if n > 0 or out:find('<w:i/>', 1, true) then return out end
  local at
  for _, name in ipairs(AFTER_I) do
    local p = rpr:find('<w:' .. name .. '[%s/>]')
    if p and (not at or p < at) then at = p end
  end
  at = at or rpr:find('</w:rPr>', 1, true)
  return rpr:sub(1, at - 1) .. '<w:i/>' .. rpr:sub(at)
end

local function fix_tables(text, limit, avail)
  if not text:find("<w:tbl", 1, true) then
    return text, false
  end

  local changed = false

  local n
  text, n = text:gsub('(<w:tblLayout[^/>]-w:type=")fixed(")', '%1autofit%2')
  changed = changed or n > 0

  text = text:gsub("<w:tblPr>(.-)</w:tblPr>", function(props)
    local inner = props
    local replaced
    inner, replaced = inner:gsub("<w:tblW[^/>]-/>",
      '<w:tblW w:type="pct" w:w="5000"/>', 1)
    if replaced == 0 then
      inner = '<w:tblW w:type="pct" w:w="5000"/>' .. inner
    end
    if inner ~= props then changed = true end
    return "<w:tblPr>" .. inner .. "</w:tblPr>"
  end)

  text = text:gsub("(<w:tbl[%s>].-</w:tbl>)", function(tbl)
    for _, step in ipairs({content_fit, repair_min}) do
      local ok, sized = pcall(step, tbl, limit, avail or limit)
      if ok and sized then
        changed = true
        return sized
      end
      if not ok then
        io.stderr:write('unl-docx-tables.lua: column sizing skipped for a table: ' .. tostring(sized) .. '\n')
      end
    end
    local fitted, scaled = fit_grid(tbl, limit)
    if scaled then changed = true end
    return fitted
  end)

  local noted = 0
  text = text:gsub('(<w:r[%s>].-</w:r>)', function(run)
    local r, rpr, rest = run:match('^(<w:r[^>]*>)(<w:rPr>.-</w:rPr>)<w:t[^>]*>Note%. (.*)$')
    if not r then return nil end
    noted = noted + 1
    return r .. italic_rpr(rpr) .. '<w:t>Note.</w:t></w:r>'
      .. r .. rpr .. '<w:t xml:space="preserve"> ' .. rest
  end)
  if noted > 0 then
    noted_count = noted_count + noted
    changed = true
  end

  return text, changed
end

local function raw_filter_for(limit, avail)
  return function(el)
    if el.format ~= "openxml" then return nil end
    local text, changed = fix_tables(el.text, limit, avail)
    if not changed then return nil end
    el.text = text
    return el
  end
end

local function is_landscape(div)
  return div.classes:includes('landscape') or div.classes:includes('unl-landscape')
end

if not is_docx() then
  return {}
end

local portrait = raw_filter_for(portrait_limit, read_portrait_avail())

return {
  {
    traverse = 'topdown',
    Div = function(div)
      if not is_landscape(div) then return nil end
      landscape_limit = landscape_limit or read_landscape_limit()
      local wide = raw_filter_for(landscape_limit)
      return div:walk({ RawBlock = wide, RawInline = wide }), false
    end,
    RawBlock  = portrait,
    RawInline = portrait,
  },
  {
    Pandoc = function()
      io.stderr:write(string.format('unl-docx-tables.lua: %d tables sized by content, %d widened to their longest word, %d Note labels in italics%s\n', sized_count, repaired_count, noted_count,
        #smaller_font > 0 and ('; smaller type: ' .. table.concat(smaller_font, ', ')) or ''))
      return nil
    end,
  },
}
