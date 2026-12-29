-- unl-docx-finish.lua: last fixes to the finished Word file (render-all.sh runs it).
-- usage: quarto pandoc lua unl-docx-finish.lua IN.docx [OUT.docx [_quarto.yml]]

local IN, OUT, YML = arg[1], arg[2] or arg[1], arg[3] or '_quarto.yml'
if not IN then
  io.stderr:write('usage: quarto pandoc lua unl-docx-finish.lua IN.docx [OUT.docx [_quarto.yml]]\n')
  os.exit(2)
end

local report = {}
local function rep(fmt, ...) report[#report + 1] = string.format(fmt, ...) end

local function tag_end(s, i)
  local j = i
  while true do
    local k = s:find('[>"\']', j + 1)
    if not k then error('unl-docx-finish.lua: unterminated tag at ' .. i) end
    local c = s:sub(k, k)
    if c == '>' then return k end
    local close = s:find(c, k + 1, true)
    if not close then error('unl-docx-finish.lua: unterminated attribute at ' .. k) end
    j = close
  end
end

local function parse(s)
  local root = { name = '#document', s = 1, oe = 0, cs = #s + 1, e = #s, kids = {} }
  local stack, top, pos = { root }, 1, 1
  while true do
    local lt = s:find('<', pos, true)
    if not lt then break end
    local c = s:byte(lt + 1)
    if c == 63 then
      pos = assert(s:find('?>', lt + 2, true), 'unl-docx-finish.lua: bad processing instruction') + 2
    elseif c == 33 then
      if s:sub(lt, lt + 3) == '<!--' then
        pos = assert(s:find('-->', lt + 4, true), 'unl-docx-finish.lua: bad comment') + 3
      elseif s:sub(lt, lt + 8) == '<![CDATA[' then
        pos = assert(s:find(']]>', lt + 9, true), 'unl-docx-finish.lua: bad CDATA') + 3
      else
        pos = tag_end(s, lt) + 1
      end
    elseif c == 47 then
      local gt = assert(s:find('>', lt + 2, true), 'unl-docx-finish.lua: bad end tag')
      local name = s:match('^</%s*([^%s>]+)', lt)
      local node = stack[top]
      if node.name ~= name then
        error(('unl-docx-finish.lua: end tag %s does not match %s at %d'):format(name, node.name, lt))
      end
      node.cs, node.e = lt, gt
      stack[top] = nil
      top = top - 1
      pos = gt + 1
    else
      local gt = tag_end(s, lt)
      local node = { name = s:match('^<([^%s/>]+)', lt), s = lt, oe = gt, kids = {} }
      local kids = stack[top].kids
      kids[#kids + 1] = node
      if s:byte(gt - 1) == 47 then
        node.e = gt
      else
        top = top + 1
        stack[top] = node
      end
      pos = gt + 1
    end
  end
  if top ~= 1 then error('unl-docx-finish.lua: unclosed element ' .. tostring(stack[top].name)) end
  return root
end

local function child(n, name)
  for _, k in ipairs(n.kids) do
    if k.name == name then return k end
  end
end

local function children(n, name)
  local r = {}
  for _, k in ipairs(n.kids) do
    if k.name == name then r[#r + 1] = k end
  end
  return r
end

local function walk(n, f)
  for _, k in ipairs(n.kids) do
    f(k)
    walk(k, f)
  end
end

local function pesc(x) return (x:gsub('%p', '%%%0')) end

local function attr(s, n, name)
  local open = s:sub(n.s, n.oe)
  local p = '%s' .. pesc(name) .. '%s*=%s*'
  return open:match(p .. '"([^"]*)"') or open:match(p .. "'([^']*)'")
end

local function set_attr(open, name, value)
  local new, k = open:gsub('(%s' .. pesc(name) .. '%s*=%s*)(["\'])(.-)%2',
    function(pre, q) return pre .. q .. value .. q end, 1)
  if k > 0 then return new end
  if open:sub(-2) == '/>' then return open:sub(1, -3) .. ' ' .. name .. '="' .. value .. '"/>' end
  return open:sub(1, -2) .. ' ' .. name .. '="' .. value .. '">'
end

local ENT = { lt = '<', gt = '>', amp = '&', quot = '"', apos = "'" }
local function unescape(t)
  return (t:gsub('&(#?)([xX]?)(%w+);', function(hash, x, v)
    if hash == '' then return ENT[v] end
    local n = (x ~= '') and tonumber(v, 16) or tonumber(v)
    return n and utf8.char(n) or nil
  end))
end

local function xesc(t)
  return (t:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'))
end

local function text_of(s, n)
  local out = {}
  walk(n, function(k)
    if k.name == 'w:t' and k.cs then out[#out + 1] = s:sub(k.oe + 1, k.cs - 1) end
  end)
  return unescape(table.concat(out))
end

local WS = { [9] = true, [10] = true, [11] = true, [12] = true, [13] = true, [28] = true, [29] = true,
  [30] = true, [31] = true, [32] = true, [0x85] = true, [0xA0] = true, [0x1680] = true, [0x2028] = true,
  [0x2029] = true, [0x202F] = true, [0x205F] = true, [0x3000] = true }
for c = 0x2000, 0x200A do WS[c] = true end
local function lstrip(t)
  for p, cp in utf8.codes(t) do
    if not WS[cp] then return t:sub(p) end
  end
  return ''
end

local function kid_seg(s, n, i)
  local k, nx = n.kids[i], n.kids[i + 1]
  local stop = nx and (nx.s - 1) or (n.cs and (n.cs - 1)) or k.e
  return s:sub(k.s, stop)
end

local function lead(s, n)
  if not n.cs then return '' end
  local f = n.kids[1]
  return s:sub(n.oe + 1, (f and f.s or n.cs) - 1)
end

local function opened(s, n)
  local open = s:sub(n.s, n.oe)
  if n.cs then return open end
  return (open:gsub('%s*/>$', '>'))
end

local function apply(s, edits)
  for i, ed in ipairs(edits) do ed[4] = i end
  table.sort(edits, function(x, y)
    if x[1] ~= y[1] then return x[1] < y[1] end
    if x[2] ~= y[2] then return x[2] < y[2] end
    return x[4] < y[4]
  end)
  local out, pos = {}, 1
  for _, ed in ipairs(edits) do
    if ed[1] < pos then error(('unl-docx-finish.lua: overlapping edits at %d'):format(ed[1])) end
    out[#out + 1] = s:sub(pos, ed[1] - 1)
    out[#out + 1] = ed[3]
    pos = ed[2] + 1
  end
  out[#out + 1] = s:sub(pos)
  return table.concat(out)
end

local function body_of(root)
  local d = child(root, 'w:document')
  local b = d and child(d, 'w:body')
  assert(b, 'unl-docx-finish.lua: word/document.xml has no w:body')
  return b
end

local function sib(list, i, step)
  local j = i + step
  while list[j] and (list[j].name == 'w:bookmarkStart' or list[j].name == 'w:bookmarkEnd') do j = j + step end
  return list[j], j
end

local function read_file(path)
  local f = assert(io.open(path, 'rb'))
  local d = f:read('a')
  f:close()
  return d
end

local archive = pandoc.zip.Archive(read_file(IN))
local order, data, mtime = {}, {}, {}
for _, entry in ipairs(archive.entries) do
  order[#order + 1] = entry.path
  data[entry.path] = entry:contents()
  mtime[entry.path] = entry.modtime
end
assert(data['word/document.xml'], 'unl-docx-finish.lua: not a Word file (no word/document.xml): ' .. IN)

local s = data['word/document.xml']

local PPR_FLAGS = { ['w:pStyle'] = 1, ['w:keepNext'] = 2, ['w:keepLines'] = 3, ['w:pageBreakBefore'] = 4 }

local function with_ppr_flags(p, flags)
  local pp = child(p, 'w:pPr')
  if not pp then
    local t = {}
    for _, f in ipairs(flags) do t[#t + 1] = '<' .. f .. '/>' end
    local tail = p.cs and s:sub(p.oe + 1, p.e) or '</w:p>'
    return opened(s, p) .. '<w:pPr>' .. table.concat(t) .. '</w:pPr>' .. tail
  end
  local segs = {}
  for i, k in ipairs(pp.kids) do segs[#segs + 1] = { name = k.name, text = kid_seg(s, pp, i) } end
  for _, f in ipairs(flags) do
    local have = false
    for _, g in ipairs(segs) do
      if g.name == f then have = true end
    end
    if not have then
      local at = 0
      for i, g in ipairs(segs) do
        if PPR_FLAGS[g.name] and PPR_FLAGS[g.name] < PPR_FLAGS[f] then at = i end
      end
      table.insert(segs, at + 1, { name = f, text = '<' .. f .. '/>' })
    end
  end
  local inner = {}
  for _, g in ipairs(segs) do inner[#inner + 1] = g.text end
  local new_pp = opened(s, pp) .. lead(s, pp) .. table.concat(inner) .. (pp.cs and s:sub(pp.cs, pp.e) or '</w:pPr>')
  return s:sub(p.s, pp.s - 1) .. new_pp .. s:sub(pp.e + 1, p.e)
end

local function is_pagebreak_para(p)
  if p.name ~= 'w:p' then return false end
  local brs = 0
  for _, c in ipairs(p.kids) do
    if c.name ~= 'w:pPr' then
      if c.name ~= 'w:r' then return false end
      for _, rc in ipairs(c.kids) do
        if rc.name ~= 'w:rPr' then
          if rc.name == 'w:br' and attr(s, rc, 'w:type') == 'page' then
            brs = brs + 1
          else
            return false
          end
        end
      end
    end
  end
  return brs > 0
end

local function layout_cell(t)
  if t.name ~= 'w:tbl' then return nil end
  local rows = children(t, 'w:tr')
  if #rows ~= 1 then return nil end
  local cells = children(rows[1], 'w:tc')
  if #cells ~= 1 or not child(cells[1], 'w:tbl') then return nil end
  return cells[1]
end

do
  local root = parse(s)
  local bk = body_of(root).kids
  local edits, pending = {}, {}
  local pb, unwrapped = 0, 0
  for i, e in ipairs(bk) do
    if is_pagebreak_para(e) and bk[i + 1] and layout_cell(bk[i + 1]) then
      edits[#edits + 1] = { e.s, e.e, '' }
      pending[bk[i + 1]] = true
      pb = pb + 1
    end
  end
  for _, e in ipairs(bk) do
    local cell = layout_cell(e)
    if cell then
      local idx, first_tbl = {}, nil
      for j, c in ipairs(cell.kids) do
        if c.name ~= 'w:tcPr' then
          idx[#idx + 1] = j
          if c.name == 'w:tbl' and not first_tbl then first_tbl = #idx end
        end
      end
      local brk = pending[e]
      local parts = {}
      for n, j in ipairs(idx) do
        local c = cell.kids[j]
        local seg = kid_seg(s, cell, j)
        if c.name == 'w:p' then
          local flags = {}
          if n < first_tbl then flags[#flags + 1] = 'w:keepNext' end
          if brk then
            flags[#flags + 1] = 'w:pageBreakBefore'
            brk = false
          end
          if #flags > 0 then seg = with_ppr_flags(c, flags) .. seg:sub(c.e - c.s + 2) end
        end
        parts[#parts + 1] = seg
      end
      edits[#edits + 1] = { e.s, e.e, table.concat(parts) }
      unwrapped = unwrapped + 1
    end
  end
  s = apply(s, edits)
  rep('document: %d page-break paragraphs before tables replaced by page break before', pb)
  rep('document: %d one-cell layout tables unwrapped (data tables now at body level)', unwrapped)
end

local TRPR_BEFORE_CANTSPLIT = { ['w:cnfStyle'] = true, ['w:divId'] = true, ['w:gridBefore'] = true,
  ['w:gridAfter'] = true, ['w:wBefore'] = true, ['w:wAfter'] = true }
local PPR_AFTER_SPACING = { 'w:ind', 'w:contextualSpacing', 'w:mirrorIndents', 'w:suppressOverlap', 'w:jc',
  'w:textDirection', 'w:textAlignment', 'w:textboxTightWrap', 'w:outlineLvl', 'w:divId', 'w:cnfStyle',
  'w:rPr', 'w:sectPr', 'w:pPrChange' }
local FONT_ATTRS = { 'w:ascii', 'w:hAnsi', 'w:eastAsia', 'w:cs' }

local function is_note(p) return lstrip(text_of(s, p)):sub(1, 5) == 'Note.' end

do
  local root = parse(s)
  local body = body_of(root)
  local edits = {}
  local cant, hel, restyled, single = 0, 0, 0, 0

  walk(root, function(tr)
    if tr.name ~= 'w:tr' then return end
    local trpr = child(tr, 'w:trPr')
    if not trpr then
      if not tr.cs then
        edits[#edits + 1] = { tr.s, tr.e, opened(s, tr) .. '<w:trPr><w:cantSplit/></w:trPr></w:tr>' }
      else
        local ex = child(tr, 'w:tblPrEx')
        local at = ex and (ex.e + 1) or (tr.oe + 1)
        edits[#edits + 1] = { at, at - 1, '<w:trPr><w:cantSplit/></w:trPr>' }
      end
      cant = cant + 1
    elseif not child(trpr, 'w:cantSplit') then
      if not trpr.cs then
        edits[#edits + 1] = { trpr.s, trpr.e, '<w:trPr><w:cantSplit/></w:trPr>' }
      else
        local at = trpr.oe + 1
        for _, k in ipairs(trpr.kids) do
          if TRPR_BEFORE_CANTSPLIT[k.name] then at = k.e + 1 end
        end
        edits[#edits + 1] = { at, at - 1, '<w:cantSplit/>' }
      end
      cant = cant + 1
    end
  end)

  walk(root, function(rf)
    if rf.name ~= 'w:rFonts' then return end
    local open, total = s:sub(rf.s, rf.oe), 0
    for _, a in ipairs(FONT_ATTRS) do
      local k
      open, k = open:gsub('(%s' .. pesc(a) .. '%s*=%s*)(["\'])Helvetica%2', '%1%2Times New Roman%2')
      total = total + k
    end
    if total > 0 then
      edits[#edits + 1] = { rf.s, rf.oe, open }
      hel = hel + total
    end
  end)

  local bk = body.kids
  for i, p in ipairs(bk) do
    if p.name == 'w:p' and is_note(p) then
      local prev, j = sib(bk, i, -1)
      if prev and prev.name == 'w:p' and lstrip(text_of(s, prev)) == '' then prev = sib(bk, j, -1) end
      if prev and prev.name == 'w:tbl' then
        local pp = child(p, 'w:pPr')
        if not pp then
          if p.cs then
            edits[#edits + 1] = { p.oe + 1, p.oe, '<w:pPr><w:pStyle w:val="Note"/></w:pPr>' }
          else
            edits[#edits + 1] = { p.s, p.e, opened(s, p) .. '<w:pPr><w:pStyle w:val="Note"/></w:pPr></w:p>' }
          end
          restyled = restyled + 1
        else
          local ps = child(pp, 'w:pStyle')
          if not ps then
            if pp.cs then
              edits[#edits + 1] = { pp.oe + 1, pp.oe, '<w:pStyle w:val="Note"/>' }
            else
              edits[#edits + 1] = { pp.s, pp.e, '<w:pPr><w:pStyle w:val="Note"/></w:pPr>' }
            end
            restyled = restyled + 1
          elseif attr(s, ps, 'w:val') ~= 'Note' then
            edits[#edits + 1] = { ps.s, ps.oe, set_attr(s:sub(ps.s, ps.oe), 'w:val', 'Note') }
            restyled = restyled + 1
          end
        end
      end
    end
  end

  local function in_tables(n, intbl)
    for _, k in ipairs(n.kids) do
      if intbl and k.name == 'w:p' and is_note(k) then
        local pp = child(k, 'w:pPr')
        if pp then
          local sp = child(pp, 'w:spacing')
          if sp then
            local old = s:sub(sp.s, sp.oe)
            local open = set_attr(set_attr(old, 'w:line', '240'), 'w:lineRule', 'auto')
            if attr(s, sp, 'w:line') ~= '240' or attr(s, sp, 'w:lineRule') ~= 'auto' then
              edits[#edits + 1] = { sp.s, sp.oe, open }
              single = single + 1
            end
          else
            local new_sp = '<w:spacing w:line="240" w:lineRule="auto"/>'
            local ref
            for _, name in ipairs(PPR_AFTER_SPACING) do
              ref = child(pp, name)
              if ref then break end
            end
            if ref then
              edits[#edits + 1] = { ref.s, ref.s - 1, new_sp }
            elseif pp.cs then
              edits[#edits + 1] = { pp.cs, pp.cs - 1, new_sp }
            else
              edits[#edits + 1] = { pp.s, pp.e, '<w:pPr>' .. new_sp .. '</w:pPr>' }
            end
            single = single + 1
          end
        end
      end
      in_tables(k, intbl or k.name == 'w:tbl')
    end
  end
  in_tables(root, false)

  s = apply(s, edits)
  rep('document: %d table rows set not to break across pages', cant)
  rep('document: %d Helvetica font settings set to Times New Roman', hel)
  rep('document: %d table Notes after a table set in the Note style', restyled)
  rep('document: %d Notes inside tables single-spaced', single)
end

do
  local dead = 0
  if s:find('<w:hyperlink[^>]-w:anchor=') then
    local root = parse(s)
    local marks = {}
    walk(root, function(b)
      if b.name == 'w:bookmarkStart' then
        local nm = attr(s, b, 'w:name')
        if nm then marks[nm] = true end
      end
    end)
    local edits = {}
    local function links(n)
      for _, h in ipairs(n.kids) do
        if h.name == 'w:hyperlink' then
          local a = attr(s, h, 'w:anchor')
          if a and not marks[a] and not attr(s, h, 'r:id') then
            local parts = {}
            for i, r in ipairs(h.kids) do
              local seg = kid_seg(s, h, i)
              if r.name == 'w:r' then
                local rpr = child(r, 'w:rPr')
                if rpr then
                  local cut = {}
                  for _, rs in ipairs(children(rpr, 'w:rStyle')) do
                    if attr(s, rs, 'w:val') == 'Hyperlink' then cut[#cut + 1] = { rs.s - r.s + 1, rs.e - r.s + 1, '' } end
                  end
                  if #cut > 0 then
                    local rtext = s:sub(r.s, r.e)
                    seg = apply(rtext, cut) .. seg:sub(r.e - r.s + 2)
                  end
                end
              end
              parts[#parts + 1] = seg
            end
            edits[#edits + 1] = { h.s, h.e, lead(s, h) .. table.concat(parts) }
            dead = dead + 1
          else
            links(h)
          end
        else
          links(h)
        end
      end
    end
    links(root)
    s = apply(s, edits)
  end
  rep('document: %d links to missing bookmarks made plain text', dead)
end

local LAND_HDR = 'header-landscape.xml'
local HDR_TYPE = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/header'
local HDR_CT = 'application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml'
local SPACER_PPR = '<w:pPr><w:pStyle w:val="BodyText"/><w:spacing w:before="0" w:after="0" w:line="20" ' ..
  'w:lineRule="exact"/><w:rPr><w:vanish/><w:sz w:val="2"/><w:szCs w:val="2"/></w:rPr></w:pPr>'

local function plain_replace(str, find, repl)
  local a, b = str:find(find, 1, true)
  if not a then return str, false end
  return str:sub(1, a - 1) .. repl .. str:sub(b + 1), true
end

do
  local root = parse(s)
  local body = body_of(root)
  local edits = {}

  local land = 0
  local rels = data['word/_rels/document.xml.rels'] or ''
  local page_rid, page_part
  for r in rels:gmatch('<Relationship%s[^>]*>') do
    if r:find('relationships/header', 1, true) then
      local tgt = r:match('Target="([^"]+)"')
      local rid = r:match('Id="([^"]+)"')
      if tgt and rid then
        local part = 'word/' .. tgt:gsub('^/+', ''):gsub('word/', '')
        if (data[part] or ''):find('PAGE', 1, true) then page_rid, page_part = rid, part end
      end
    end
  end
  local land_rid
  for r in rels:gmatch('<Relationship%s[^>]*>') do
    if r:find('Target="/?w?o?r?d?/?' .. pesc(LAND_HDR) .. '"') then land_rid = r:match('Id="([^"]+)"') end
  end
  local new_part = false
  if page_rid and not land_rid and not data['word/' .. LAND_HDR] then
    local used = {}
    for id in rels:gmatch('Id="(rId%d+)"') do used[id] = true end
    local k = 901
    while used['rId' .. k] do k = k + 1 end
    land_rid = 'rId' .. k
    new_part = true
  end
  if land_rid then
    walk(root, function(sp)
      if sp.name ~= 'w:sectPr' then return end
      local pgsz = child(sp, 'w:pgSz')
      if not pgsz or attr(s, pgsz, 'w:orient') ~= 'landscape' then return end
      local changed = false
      for _, hr in ipairs(children(sp, 'w:headerReference')) do
        if attr(s, hr, 'w:type') == 'default' and attr(s, hr, 'r:id') ~= land_rid then
          edits[#edits + 1] = { hr.s, hr.oe, set_attr(s:sub(hr.s, hr.oe), 'r:id', land_rid) }
          changed = true
        end
      end
      local pgmar = child(sp, 'w:pgMar')
      if pgmar then
        local old = s:sub(pgmar.s, pgmar.oe)
        local open = set_attr(old, 'w:top', '2160')
        open = set_attr(open, 'w:bottom', '1440')
        open = set_attr(open, 'w:left', '1440')
        open = set_attr(open, 'w:right', '1800')
        if open ~= old then
          edits[#edits + 1] = { pgmar.s, pgmar.oe, open }
          changed = true
        end
      end
      if changed then land = land + 1 end
    end)
  end
  if new_part and land > 0 then
    local page_xml = data[page_part]
    local prolog, hdr_open = page_xml:match('^(<%?xml[^>]*%?>%s*)(<w:hdr[%s>][^>]*>)')
    if not hdr_open then
      prolog, hdr_open = '', page_xml:match('^(<w:hdr[%s>][^>]*>)')
    end
    assert(hdr_open, 'unl-docx-finish.lua: the page-number header has no w:hdr start tag')
    local p_inner = assert(page_xml:match('<w:p>(.-)</w:p>'), 'unl-docx-finish.lua: no paragraph in the page-number header')
    p_inner = p_inner:gsub('^<w:pPr>.-</w:pPr>', '', 1)
    local W_CELL, H_CELL = 360, 1440
    local X = 15840 - 1440 - W_CELL
    local Y = 12240 - 1440 - H_CELL
    local tbl = ('<w:tbl><w:tblPr><w:tblpPr w:leftFromText="0" w:rightFromText="0" w:topFromText="0" ' ..
      'w:bottomFromText="0" w:horzAnchor="page" w:vertAnchor="page" w:tblpX="%d" w:tblpY="%d"/>' ..
      '<w:tblW w:w="%d" w:type="dxa"/><w:tblLayout w:type="fixed"/><w:tblCellMar>' ..
      '<w:top w:w="0" w:type="dxa"/><w:left w:w="0" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/>' ..
      '<w:right w:w="0" w:type="dxa"/></w:tblCellMar><w:tblLook w:val="0000"/></w:tblPr>' ..
      '<w:tblGrid><w:gridCol w:w="%d"/></w:tblGrid><w:tr><w:trPr><w:trHeight w:val="%d" w:hRule="exact"/>' ..
      '</w:trPr><w:tc><w:tcPr><w:tcW w:w="%d" w:type="dxa"/><w:textDirection w:val="tbRl"/></w:tcPr>' ..
      '<w:p><w:pPr><w:pStyle w:val="Header"/><w:spacing w:before="0" w:after="0" w:line="240" ' ..
      'w:lineRule="auto"/><w:ind w:left="0" w:right="0" w:firstLine="0"/><w:jc w:val="right"/></w:pPr>'):format(
      X, Y, W_CELL, W_CELL, H_CELL, W_CELL) .. p_inner .. '</w:p></w:tc></w:tr></w:tbl>'
    local hdr = prolog .. hdr_open .. tbl .. '<w:p><w:pPr><w:pStyle w:val="Header"/></w:pPr></w:p></w:hdr>'
    parse(hdr)
    data['word/' .. LAND_HDR] = hdr
    order[#order + 1] = 'word/' .. LAND_HDR
    mtime['word/' .. LAND_HDR] = mtime[page_part]
    data['word/_rels/document.xml.rels'] = plain_replace(rels, '</Relationships>',
      '<Relationship Id="' .. land_rid .. '" Type="' .. HDR_TYPE .. '" Target="' .. LAND_HDR .. '"/></Relationships>')
    data['[Content_Types].xml'] = plain_replace(data['[Content_Types].xml'], '</Types>',
      '<Override PartName="/word/' .. LAND_HDR .. '" ContentType="' .. HDR_CT .. '"/></Types>')
  end
  rep('document: %d landscape sections set up as UNL asks (binding margin on the landscape top edge; ' ..
    'page number turned, at the portrait upper right)', land)

  local oneline, odd = 0, {}
  walk(body, function(p)
    if p.name ~= 'w:p' then return end
    local pp = child(p, 'w:pPr')
    local ps = pp and child(pp, 'w:pStyle')
    if not ps or attr(s, ps, 'w:val') ~= 'Heading1' then return end
    local t = text_of(s, p)
    local hit = false
    for _, w in ipairs({ 'CHAPTER', 'APPENDIX' }) do
      if t:match('^' .. w .. '\194\160[0-9A-Z]') or t:match('^' .. w .. ' [0-9A-Z]') then hit = true end
    end
    if not hit then return end
    local brs = {}
    walk(p, function(b)
      if b.name == 'w:br' then
        local ty = attr(s, b, 'w:type')
        if ty == nil or ty == 'textWrapping' then brs[#brs + 1] = b end
      end
    end)
    if #brs ~= 1 then
      if not t:find(': ', 1, true) then odd[#odd + 1] = t:sub(1, 40) end
      return
    end
    edits[#edits + 1] = { brs[1].s, brs[1].e, '<w:t xml:space="preserve">: </w:t>' }
    oneline = oneline + 1
  end)
  rep('document: %d chapter and appendix headings on one line (CHAPTER 1: INTRODUCTION)%s', oneline,
    #odd > 0 and ('; NOT CHANGED (no single line break): ' .. table.concat(odd, '; ')) or '')

  local spacers = 0
  local bk = body.kids
  for i, p in ipairs(bk) do
    if p.name == 'w:p' and lstrip(text_of(s, p)) == '' then
      local pp = child(p, 'w:pPr')
      local prv, nxt = sib(bk, i, -1), sib(bk, i, 1)
      local skip = (pp and child(pp, 'w:sectPr')) or not prv or not nxt or prv.name ~= 'w:tbl' or nxt.name ~= 'w:tbl'
      if not skip then
        for _, c in ipairs(p.kids) do
          if c.name == 'w:r' and (child(c, 'w:drawing') or child(c, 'w:fldChar')) then skip = true end
        end
      end
      local new = opened(s, p) .. SPACER_PPR .. '</w:p>'
      if not skip and s:sub(p.s, p.e) ~= new then
        edits[#edits + 1] = { p.s, p.e, new }
        spacers = spacers + 1
      end
    end
  end
  rep('document: %d empty paragraphs between two tables hidden and set to 1 pt', spacers)

  s = apply(s, edits)
end
data['word/document.xml'] = s

do
  local title, author
  local f = io.open(YML, 'rb')
  if f then
    local yml = f:read('a')
    f:close()
    local ok, doc = pcall(pandoc.read, '---\n' .. yml .. '\n---\n', 'markdown-smart')
    if ok then
      local m = doc.meta
      local book = m.book or {}
      local function str(v)
        if v == nil then return nil end
        local x
        if pandoc.utils.type(v) == 'List' then
          local t = {}
          for _, item in ipairs(v) do t[#t + 1] = pandoc.utils.stringify(item) end
          x = table.concat(t, '; ')
        else
          x = pandoc.utils.stringify(v)
        end
        return x ~= '' and x or nil
      end
      title = str(book.title) or str(m.title)
      author = str(book.author) or str(m.author)
    end
  end
  local core = data['docProps/core.xml']
  if core and title then
    local tag = '<dc:title>' .. xesc(title) .. '</dc:title>'
    local new, k = core:gsub('<dc:title>.-</dc:title>', function() return tag end)
    if k == 0 then new, k = core:gsub('<dc:title%s*/>', function() return tag end) end
    if k == 0 then new = plain_replace(core, '</cp:coreProperties>', tag .. '</cp:coreProperties>') end
    core = new
  end
  if core and author then
    local tag = '<dc:creator>' .. xesc(author) .. '</dc:creator>'
    local new, k = core:gsub('<dc:creator>.-</dc:creator>', function() return tag end)
    if k == 0 then new, k = core:gsub('<dc:creator%s*/>', function() return tag end) end
    if k == 0 then new = plain_replace(core, '</cp:coreProperties>', tag .. '</cp:coreProperties>') end
    core = new
  end
  if core and (title or author) then
    rep(core == data['docProps/core.xml'] and 'file: title and author already set' or 'file: title and author set')
    data['docProps/core.xml'] = core
  else
    rep('file: title and author NOT set (no title or author found in %s)', YML)
  end
  if data['docProps/custom.xml'] then
    data['docProps/custom.xml'] = nil
    local o = {}
    for _, n in ipairs(order) do
      if n ~= 'docProps/custom.xml' then o[#o + 1] = n end
    end
    order = o
    data['_rels/.rels'] = data['_rels/.rels']:gsub('<Relationship [^>]*Target="/?docProps/custom%.xml"[^>]*/>', '')
    data['[Content_Types].xml'] = data['[Content_Types].xml']:gsub(
      '<Override [^>]*PartName="/docProps/custom%.xml"[^>]*/>', '')
    rep("file: Quarto's custom properties removed")
  end
end

for _, part in ipairs({ 'word/document.xml', 'word/_rels/document.xml.rels', '[Content_Types].xml' }) do
  parse(data[part])
end
local entries = {}
local function add(name)
  entries[#entries + 1] = pandoc.zip.Entry(name, data[name], mtime[name])
end
add('[Content_Types].xml')
for _, name in ipairs(order) do
  if name ~= '[Content_Types].xml' then add(name) end
end
local tmp = OUT .. '.finish-tmp'
local fh = assert(io.open(tmp, 'wb'))
fh:write(pandoc.zip.Archive(entries):bytestring())
fh:close()
assert(os.rename(tmp, OUT))
print('unl-docx-finish.lua: ' .. OUT)
for _, line in ipairs(report) do print('  ' .. line) end
