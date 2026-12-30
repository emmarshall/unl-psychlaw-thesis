-- dissapa-static-table.lua: resolves citations and rich cells in static dissAPA tables (post-render, after citeprocr.lua).

local prefix = 'DISSAPACELL'
local function fail(s) assert(false, 'dissapa-static-table: ' .. s) end
local function xml(s)
  return tostring(s):gsub('&','&amp;'):gsub('<','&lt;'):gsub('>','&gt;'):gsub('"','&quot;'):gsub("'",'&apos;')
end
local function bookmark_name(s)
  local first = s:sub(1,1)
  if (first:match('%a') or (first:byte() and first:byte() >= 128)) and (utf8.len(s) or #s) <= 40 then return s end
  return 'X' .. pandoc.utils.sha1(s):sub(2)
end
local function run(s, base, style)
  local pr = base or ''
  if style.bold then pr = pr:gsub('<w:b[^>]*/>',''):gsub('<w:bCs[^>]*/>','') .. '<w:b/><w:bCs/>' end
  if style.italic then pr = pr:gsub('<w:i[^>]*/>',''):gsub('<w:iCs[^>]*/>','') .. '<w:i/><w:iCs/>' end
  if style.vertical then pr = pr:gsub('<w:vertAlign[^>]*/>','') .. '<w:vertAlign w:val="'..style.vertical..'"/>' end
  if style.strike then pr = pr .. '<w:strike/>' end
  if style.underline then pr = pr .. '<w:u w:val="single"/>' end
  if style.smallcaps then pr = pr .. '<w:smallCaps/>' end
  if style.code then pr = pr .. '<w:rFonts w:ascii="Courier New" w:hAnsi="Courier New"/>' end
  return '<w:r>' .. (pr ~= '' and '<w:rPr>'..pr..'</w:rPr>' or '') .. '<w:t xml:space="preserve">' .. xml(s) .. '</w:t></w:r>'
end
local function styled(style, key, value)
  local result = {}; for k,v in pairs(style) do result[k]=v end; result[key]=value; return result
end
local function docx_inlines(inlines, base, style)
  local out = {}
  for _,x in ipairs(inlines) do
    local t = x.t
    if t == 'Str' then out[#out+1]=run(x.text,base,style)
    elseif t == 'Space' or t == 'SoftBreak' then out[#out+1]=run(' ',base,style)
    elseif t == 'LineBreak' then out[#out+1]='<w:r><w:br/></w:r>'
    elseif t == 'Strong' then out[#out+1]=docx_inlines(x.content,base,styled(style,'bold',true))
    elseif t == 'Emph' then out[#out+1]=docx_inlines(x.content,base,styled(style,'italic',true))
    elseif t == 'Superscript' then out[#out+1]=docx_inlines(x.content,base,styled(style,'vertical','superscript'))
    elseif t == 'Subscript' then out[#out+1]=docx_inlines(x.content,base,styled(style,'vertical','subscript'))
    elseif t == 'SmallCaps' then out[#out+1]=docx_inlines(x.content,base,styled(style,'smallcaps',true))
    elseif t == 'Strikeout' then out[#out+1]=docx_inlines(x.content,base,styled(style,'strike',true))
    elseif t == 'Underline' then out[#out+1]=docx_inlines(x.content,base,styled(style,'underline',true))
    elseif t == 'Code' then out[#out+1]=run(x.text,base,styled(style,'code',true))
    elseif t == 'Span' or t == 'Cite' then out[#out+1]=docx_inlines(x.content,base,style)
    elseif t == 'Quoted' then
      local a,b='“','”'; if tostring(x.quotetype) == 'SingleQuote' then a,b='‘','’' end
      out[#out+1]=run(a,base,style)..docx_inlines(x.content,base,style)..run(b,base,style)
    elseif t == 'Link' then
      local content=docx_inlines(x.content,base,style)
      if x.target:sub(1,1)=='#' then
        out[#out+1]='<w:hyperlink w:anchor="'..xml(bookmark_name(x.target:sub(2)))..'" w:history="1">'..content..'</w:hyperlink>'
      elseif x.target:match('^https?://') or x.target:match('^mailto:') then
        out[#out+1]='<w:fldSimple w:instr="'..xml(' HYPERLINK "'..x.target..'" ')..'">'..content..'</w:fldSimple>'
      else fail('unsupported DOCX link target: '..x.target) end
    else fail('unsupported DOCX inline '..t) end
  end
  return table.concat(out)
end
local function fragment(inlines, format, titles)
  local writer = format
  if format:match('^html') then writer='html' end
  local s=pandoc.write(pandoc.Pandoc({pandoc.Plain(inlines)}),writer,{wrap_text='none'})
  if format == 'typst' then
    s=s:gsub('(#ref%(<(sec%-[^>]+)>,%s*supplement:%s*%[[^%]]*%]%))',function(original,id)
      local heading=titles[id]
      if not heading then fail('section reference is not a document heading: '..id) end
      if not heading.unnumbered then return original end
      local title=pandoc.write(pandoc.Pandoc({pandoc.Plain(heading.content)}),'typst',{wrap_text='none'}):gsub('%s+$','')
      return '#link(<'..id..'>)['..title..']'
    end)
  end
  return s:gsub('%s+$','')
end
return {{Pandoc=function(doc)
  local titles={}
  local section_numbering=doc.meta["section-numbering"]
  local unnumbered_document=doc.meta["number-sections"]==false or (section_numbering~=nil and pandoc.utils.stringify(section_numbering)=="")
  if FORMAT:match('typst') then
    doc:walk({Header=function(h)
      if h.identifier~='' then titles[h.identifier]={content=h.content:clone(),unnumbered=unnumbered_document or h.classes:includes('unnumbered')} end
    end})
  end
  local cells, used = {}, {}
  doc=doc:walk({Div=function(d)
    if not d.classes:includes('dissapa-cell-carrier') then return nil end
    local token=d.attributes['data-dissapa-token']
    if not token or not token:match('^DISSAPACELL[A-Z0-9]+END$') then fail('invalid carrier token') end
    if cells[token] then fail('duplicate carrier '..token) end
    if #d.content~=1 or (d.content[1].t~='Para' and d.content[1].t~='Plain') then fail('rich cell must contain one inline paragraph: '..token) end
    d.content[1]:walk({Str=function(s)
      if s.text:find("?@",1,true) then fail("unresolved reference in rich cell: "..token) end
    end})
    cells[token]=d.content[1].content; used[token]=0
    return {}
  end})
  local function replace_raw(x)
    if not x.text:find(prefix,1,true) then return nil end
    if x.format=='openxml' then
      x.text=x.text:gsub('<w:r[%s>].-</w:r>',function(r)
        local token=r:match('(DISSAPACELL[A-Z0-9]+END)')
        if not token then return r end
        if not cells[token] then fail('missing carrier '..token) end
        local content='';for s in r:gmatch('<w:t[^>]*>(.-)</w:t>') do content=content..s end
        if content~=token then fail('DOCX token must occupy its complete text run: '..token) end
        used[token]=used[token]+1
        return docx_inlines(cells[token], r:match('<w:rPr>(.-)</w:rPr>') or '', {})
      end)
    else
      local format=x.format
      if format~='latex' and format~='tex' and not format:match('^html') and format~='typst' then fail('unsupported raw format '..format) end
      for token, inlines in pairs(cells) do
        local rendered=fragment(inlines,format=='tex' and 'latex' or format,titles)
        local count;x.text,count=x.text:gsub(token,function()return rendered end);used[token]=used[token]+count
      end
    end
    if x.text:find(prefix,1,true) then fail('unresolved token in '..x.format..' table') end
    return x
  end
  doc=doc:walk({RawBlock=replace_raw,RawInline=replace_raw})
  for token,count in pairs(used) do if count~=1 then fail('carrier token must occur exactly once in its dissAPA raw table: '..token) end end
  return doc
end}}
