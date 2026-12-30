-- unl-mask.lua: the de-identified PDF copy. Does nothing unless the metadata has `mask: true`
-- (the switch apaquarto uses) and the output is LaTeX; without it the document passes through unchanged.
--
-- With `mask: true` it
--   * leaves out the front-matter sections named in `mask-sections`
--     (default: Copyright Notice, Dedication, Acknowledgments, Grant Information): the heading and
--     everything that follows it in reading order, inside or outside any wrapper Quarto has put round
--     the heading, up to the next heading of the same or a higher level or to raw LaTeX that lays out
--     the document (\tableofcontents, \pagenumbering ...);
--   * reduces the abstract heading to the title (no author line, university line, or advisor line);
--   * turns each citation listed in `masked-citations` into apaquarto's masked citation
--     ("Masked Citation, n.d."; the reference is supplied by ../apaquarto/citeprocr.lua);
--   * removes every link whose address contains a string listed in `mask-links`
--     (an address shown in the text becomes `mask-link-text`; other link text stays, unlinked);
--   * replaces each phrase listed in `mask-text` (`find:` / `replace:`);
--   * removes the author and advisor from the metadata, so the PDF properties carry no name.
-- The title page is switched in title.tex ($if(mask)$). Set the options in _quarto-deidentified.yml.

if not FORMAT:match('latex') then return {} end

local stringify = pandoc.utils.stringify
local ptype = pandoc.utils.type

local masked = false
local sections, section_order = {}, {}   -- lower-cased heading -> name as given
local cite_keys = {}                     -- citation key -> true
local link_patterns = {}
local link_text = '[link removed for masked review]'
local text_rules = {}                    -- { find =, replace =, auto = }
local default_sections = { 'Copyright Notice', 'Dedication', 'Acknowledgments', 'Grant Information' }
local name_text = '[name removed]'
local count = { sections = {}, abstract = 0, advisor = 0, cites = {}, links = {}, text = {} }
local removed = {}                       -- one record for each section taken out
local keys = {}                          -- the opening words of each removed block, to check they are gone

local function truthy(v)
  if v == nil then return false end
  if type(v) == 'boolean' then return v end
  local s = stringify(v):lower()
  return s == 'true' or s == 'yes'
end

-- a metadata value as a list of plain strings (a single value gives a list of one)
local function strings(v)
  local out = {}
  if v == nil then return out end
  if ptype(v) == 'List' then
    for _, item in ipairs(v) do
      local s = stringify(item)
      if s ~= '' then out[#out + 1] = s end
    end
  elseif type(v) ~= 'boolean' then
    local s = stringify(v)
    if s ~= '' then out[1] = s end
  end
  return out
end

local function trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end

local function names_in(v, out)
  if v == nil then return end
  if ptype(v) == 'List' then
    for _, item in ipairs(v) do names_in(item, out) end
  elseif type(v) == 'table' and ptype(v) == 'table' then
    if v.name then names_in(type(v.name) == 'table' and v.name.literal or v.name, out) end
  elseif type(v) ~= 'boolean' then
    local s = trim(stringify(v))
    if #s >= 5 and s:find(' ', 1, true) then out[#out + 1] = s end
  end
end

local function read_meta(meta)
  masked = truthy(meta.mask)
  if not masked then return nil end

  local secs = strings(meta['mask-sections'])
  if #secs == 0 then secs = default_sections end
  for _, s in ipairs(secs) do
    local key = trim(s):lower()
    if not sections[key] then
      sections[key] = s; section_order[#section_order + 1] = key
      count.sections[key] = 0
    end
  end

  for _, key in ipairs(strings(meta['masked-citations'])) do
    key = key:gsub('^@', '')
    cite_keys[key] = true; count.cites[key] = 0
  end

  link_patterns = strings(meta['mask-links'])
  for _, p in ipairs(link_patterns) do count.links[p] = 0 end
  if meta['mask-link-text'] ~= nil then link_text = stringify(meta['mask-link-text']) end

  local rules = meta['mask-text']
  if rules ~= nil and ptype(rules) == 'List' then
    for _, r in ipairs(rules) do
      if type(r) == 'table' and r.find ~= nil then
        local find = trim(stringify(r.find))
        local replace = r.replace ~= nil and trim(stringify(r.replace)) or ''
        if find ~= '' and not replace:find(find, 1, true) then
          text_rules[#text_rules + 1] = { find = find, replace = replace }
          count.text[find] = 0
        end
      end
    end
  end

  -- safety net: the author's and advisor's names, wherever they are still printed
  local names = {}
  names_in(meta.author, names); names_in(meta.advisor, names); names_in(meta.coadvisor, names)
  if type(meta.book) == 'table' then names_in(meta.book.author, names) end
  local seen = {}
  for _, name in ipairs(names) do
    if not seen[name] and not count.text[name] then
      seen[name] = true
      text_rules[#text_rules + 1] = { find = name, replace = name_text, auto = true }
      count.text[name] = 0
    end
  end

  -- the options have been read; left in the metadata they would be walked like text
  -- (a key written as "@key" in masked-citations is itself a citation)
  meta['mask-sections'] = nil; meta['masked-citations'] = nil; meta['mask-links'] = nil
  meta['mask-link-text'] = nil; meta['mask-text'] = nil

  -- no name in the PDF properties or anywhere a template could print one
  meta.author = nil; meta.authors = nil; meta['by-author'] = nil; meta['author-meta'] = nil
  meta.advisor = nil; meta.coadvisor = nil
  meta.affiliation = nil; meta.affiliations = nil; meta.institute = nil
  if type(meta.book) == 'table' then meta.book.author = nil end
  return meta
end

-- ---------------------------------------------------------------------------------------------
-- front matter

local function is_tex(b)
  return b.format == 'tex' or b.format == 'latex'
end

-- the text of raw LaTeX standing as a block of its own (\tableofcontents, \markboth{..}{..} ...), else nil
local function raw_text(b)
  if b.t == 'RawBlock' then
    if is_tex(b) then return b.text end
    return nil
  end
  if b.t ~= 'Para' and b.t ~= 'Plain' then return nil end
  local parts = {}
  for _, x in ipairs(b.content) do
    if x.t == 'RawInline' and is_tex(x) then parts[#parts + 1] = x.text
    elseif x.t ~= 'Space' and x.t ~= 'SoftBreak' then return nil end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, ' ')
end

-- Raw LaTeX that lays out the document. A removed section ends here even when no heading follows
-- (the last front-matter section is followed by \tableofcontents, not by a heading). Other raw LaTeX
-- inside a removed section goes with it: Quarto puts \markboth{Title}{Title} straight after every
-- unnumbered chapter heading, and a section may hold \vspace, \begin{center} and the like.
local layout_commands = { 'tableofcontents', 'listoftables', 'listoffigures', 'pagenumbering', 'pagestyle',
  'frontmatter', 'mainmatter', 'backmatter', 'appendix', 'chapter', 'part', 'printbibliography', 'bibliography' }

local function is_layout(text)
  for _, name in ipairs(layout_commands) do
    if text:find('\\' .. name .. '%f[%A]') then return true end
  end
  return text:find('\\setcounter%s*{%s*page%s*}') ~= nil
end

local function brief(text, n)
  text = text:gsub('%s+', ' ')
  if #text > n then return text:sub(1, n) .. '...' end
  return text
end

local function word_count(text)
  local n = 0
  for _ in text:gmatch('%S+') do n = n + 1 end
  return n
end

-- letters and digits only, lower case: the form in which removed text is looked for afterwards
local function squash(text)
  return (text:lower():gsub('[^%w]', ''))
end

-- the opening words of a removed block, squashed; nil when too short to be told apart from other text
local function opening_key(text)
  local words = {}
  for w in text:gmatch('%S+') do
    words[#words + 1] = w
    if #words == 8 then break end
  end
  local key = squash(table.concat(words, ' '))
  if #key < 20 then return nil end
  return key, table.concat(words, ' ', 1, math.min(3, #words))
end

local function is_abstract_heading(b)
  if b.t ~= 'RawBlock' or not is_tex(b) then return false end
  local t = b.text
  return t:find('\\begin{center}', 1, true) ~= nil and t:find('\\MakeUppercase', 1, true) ~= nil
    and (t:find('Ph.D.', 1, true) ~= nil or t:find('University of', 1, true) ~= nil)
end

local function is_advisor_line(b)
  if b.t ~= 'Para' and b.t ~= 'Plain' then return false end
  for _, x in ipairs(b.content) do
    if x.t == 'Str' then return x.text:match('^Advis[eo]rs?:$') ~= nil end
    if x.t ~= 'RawInline' and x.t ~= 'Space' and x.t ~= 'SoftBreak' then return false end
  end
  return false
end

local function say(text) io.stderr:write('unl-mask.lua: ' .. text .. '\n') end

local function describe_div(b)
  local parts = {}
  for i, c in ipairs(b.classes) do
    if i > 3 then break end
    parts[#parts + 1] = '.' .. c
  end
  if b.identifier ~= '' then parts[#parts + 1] = '#' .. b.identifier end
  if b.attributes['__quarto_custom_type'] then parts[#parts + 1] = '<' .. b.attributes['__quarto_custom_type'] .. '>' end
  return 'Div' .. table.concat(parts)
end

-- A Div that stands for one of Quarto's own constructs (a float, a callout ...). Inside a section being
-- removed it goes as one piece, unless a heading sits inside it.
local function is_custom(b)
  return b.attributes['__quarto_custom'] ~= nil or b.attributes['__quarto_custom_type'] ~= nil
end

local function has_heading(blocks)
  for _, b in ipairs(blocks) do
    if b.t == 'Header' then return true end
    if b.t == 'Div' and has_heading(b.content) then return true end
  end
  return false
end

-- The front of the document as this filter received it, for the log: block kinds and sizes, no text.
local function outline(blocks)
  local total, seen, since = 0, 0, 0
  local function go(list, depth)
    for _, b in ipairs(list) do
      if total >= 260 or (seen >= #section_order and since > 14) then return end
      total = total + 1; since = since + 1
      local raw = raw_text(b)
      local d
      if b.t == 'Header' then
        local title = trim(stringify(b.content))
        d = string.format('Header %d "%s"', b.level, brief(title, 40))
        if #b.classes > 0 then d = d .. ' .' .. table.concat(b.classes, ' .') end
        if sections[title:lower()] then seen = seen + 1; since = 0 end
      elseif raw then d = b.t .. ' raw ' .. brief(raw, 56)
      elseif b.t == 'RawBlock' then d = 'RawBlock ' .. b.format
      elseif b.t == 'Div' then d = describe_div(b) .. ' (' .. #b.content .. ')'
      else d = b.t .. ' ' .. word_count(stringify(b)) .. 'w' end
      say('outline ' .. string.rep('. ', depth) .. d)
      if b.t == 'Div' then go(b.content, depth + 1) end
    end
  end
  go(blocks, 0)
end

-- Sections are taken out in reading order across the whole document, because Quarto may wrap a heading
-- (and what goes with it) in Divs of its own: the text of a section need not sit beside its heading.
local skip = nil                        -- the record of the section being taken out, or nil

local function take_out(b, raw)
  skip.blocks = skip.blocks + 1
  if raw then
    -- \markboth{Title}{Title} belongs to the heading; any other raw LaTeX counts as content
    if not raw:match('^%s*\\markboth%s*%b{}%s*%b{}%s*$') then skip.raw = skip.raw + 1 end
    if #skip.kinds < 12 then skip.kinds[#skip.kinds + 1] = '[raw ' .. brief(raw, 36) .. ']' end
  else
    local text = stringify(b)
    local n = word_count(text)
    skip.words = skip.words + n
    if #skip.kinds < 12 then skip.kinds[#skip.kinds + 1] = '[' .. b.t .. ' ' .. n .. 'w]' end
    local key, start = opening_key(text)
    if key then keys[#keys + 1] = { key = key, start = start, section = skip.name } end
  end
end

local function take_sections(blocks, path)
  local out, changed = pandoc.List(), false
  for _, b in ipairs(blocks) do
    local keep = true
    if b.t == 'Header' then
      if skip and b.level <= skip.level then
        skip.stop = 'the heading "' .. brief(trim(stringify(b.content)), 60) .. '"'
        skip = nil
      end
      if skip then
        keep = false; take_out(b, nil)       -- a lower-level heading inside the section
      else
        local key = trim(stringify(b.content)):lower()
        if sections[key] then
          skip = { name = sections[key], level = b.level, blocks = 0, words = 0, raw = 0, kinds = {}, where = path }
          removed[#removed + 1] = skip
          count.sections[key] = count.sections[key] + 1
          keep = false
        end
      end
    elseif b.t == 'Div' and not (skip and is_custom(b) and not has_heading(b.content)) then
      -- look inside: a section may start, go on, or end within it. The Div itself always stays, even
      -- when emptied: Quarto may still need it, and an empty Div prints nothing.
      local inner, inner_changed = take_sections(b.content, path .. ' > ' .. describe_div(b))
      if inner_changed then
        b.content = inner; changed = true
      end
    elseif skip then
      local raw = raw_text(b)
      if raw and is_layout(raw) then
        skip.stop = 'raw LaTeX ' .. brief(raw, 48)
        skip = nil
      elseif raw and raw:find('\\bookmarksetup%f[%A]') then
        -- Quarto's bookmark reset in front of a chapter heading: it stays, and the section goes on
      else
        keep = false; take_out(b, raw)
      end
    end
    if keep then out:insert(b) else changed = true end
  end
  return out, changed
end

local function sections_pass(doc)
  if not masked then return nil end
  outline(doc.blocks)
  local blocks, changed = take_sections(doc.blocks, 'top level')
  skip = nil      -- a section still open here ran to the end of the document; its stop stays nil and is reported
  if changed then
    doc.blocks = blocks
    return doc
  end
  return nil
end

-- the abstract heading and the advisor line under it
local function abstract_pass(blocks)
  if not masked then return nil end
  local out, changed = pandoc.List(), false
  local after_abstract = 0
  for _, b in ipairs(blocks) do
    local keep = true
    if is_abstract_heading(b) then
      local title = b.text:match('\\MakeUppercase%s*%b{}')
      if title then
        b = pandoc.RawBlock(b.format, '\\begin{center}\n' .. title .. '\n\\end{center}')
        count.abstract = count.abstract + 1
        after_abstract = 2
        changed = true
      end
    elseif after_abstract > 0 then
      after_abstract = after_abstract - 1
      if is_advisor_line(b) then
        keep = false; changed = true
        count.advisor = count.advisor + 1
        after_abstract = 0
      end
    end
    if keep then out:insert(b) end
  end
  if changed then return out end
  return nil
end

-- ---------------------------------------------------------------------------------------------
-- citations (the same step as apaquarto's apamasked.lua)

local function mask_cite(cite)
  if not masked or next(cite_keys) == nil then return nil end
  local cits, k = cite.citations, 0
  for _, c in ipairs(cits) do
    if cite_keys[c.id] then
      count.cites[c.id] = count.cites[c.id] + 1
      c.id = 'maskedreference'
      c.suffix = pandoc.Inlines({})
      k = k + 1
    end
  end
  if k == 0 then return nil end
  local kept = false
  for i = #cits, 1, -1 do
    if cits[i].id == 'maskedreference' then
      if kept then cits:remove(i) else kept = true end
    end
  end
  cite.citations = cits
  return cite
end

-- ---------------------------------------------------------------------------------------------
-- links

local function bare(s)
  return (s:gsub('^%a[%w+.-]*://', ''):gsub('^www%.', ''):gsub('/+$', ''))
end

local function pattern_for(target)
  for _, p in ipairs(link_patterns) do
    if target:find(p, 1, true) then return p end
  end
  return nil
end

local function shows_address(text, target, p)
  return text:find('://', 1, true) ~= nil or text:find(p, 1, true) ~= nil or bare(text) == bare(target)
end

local function mask_link(el)
  if not masked or #link_patterns == 0 then return nil end
  local p = pattern_for(el.target)
  if not p then return nil end
  count.links[p] = count.links[p] + 1
  if shows_address(stringify(el.content), el.target, p) then return pandoc.Str(link_text) end
  return el.content
end

-- ---------------------------------------------------------------------------------------------
-- phrases

local function plain_replace(s, find, replace)
  local out, n, pos = {}, 0, 1
  while true do
    local a, b = s:find(find, pos, true)
    if not a then break end
    out[#out + 1] = s:sub(pos, a - 1); out[#out + 1] = replace
    pos = b + 1; n = n + 1
  end
  if n == 0 then return s, 0 end
  out[#out + 1] = s:sub(pos)
  return table.concat(out), n
end

local function longest_word(s)
  local best = ''
  for w in s:gmatch('%S+') do if #w > #best then best = w end end
  return best
end

-- replaces `find` wherever it runs through consecutive words of one inline list
local function replace_phrase(inlines, find, replace)
  local probe, hit = longest_word(find), false
  for _, el in ipairs(inlines) do
    if el.t == 'Str' and el.text:find(probe, 1, true) then hit = true; break end
  end
  if not hit then return inlines, 0 end
  local total = 0
  while total < 500 do
    local parts, starts, pos = {}, {}, 1
    for i, el in ipairs(inlines) do
      local t
      if el.t == 'Str' then t = el.text
      elseif el.t == 'Space' or el.t == 'SoftBreak' then t = ' '
      else t = '\0' end
      parts[i] = t; starts[i] = pos; pos = pos + #t
    end
    local a, b = table.concat(parts):find(find, 1, true)
    if not a then break end
    local ia, ib
    for i = 1, #inlines do
      local s, e = starts[i], starts[i] + #parts[i] - 1
      if not ia and a >= s and a <= e then ia = i end
      if b >= s and b <= e then ib = i end
    end
    local new = pandoc.List()
    for i = 1, ia - 1 do new:insert(inlines[i]) end
    local before = parts[ia]:sub(1, a - starts[ia])
    if before ~= '' then new:insert(pandoc.Str(before)) end
    local first = true
    for word in replace:gmatch('%S+') do
      if not first then new:insert(pandoc.Space()) end
      new:insert(pandoc.Str(word)); first = false
    end
    local after = parts[ib]:sub(b - starts[ib] + 2)
    if after ~= '' then new:insert(pandoc.Str(after)) end
    for i = ib + 1, #inlines do new:insert(inlines[i]) end
    inlines = new
    total = total + 1
  end
  return inlines, total
end

local nested = { Emph = true, Strong = true, Span = true, Quoted = true, Link = true, SmallCaps = true,
  Superscript = true, Subscript = true, Strikeout = true, Underline = true }

local function mask_inlines(inlines)
  local changed = false
  for i, el in ipairs(inlines) do
    if nested[el.t] then
      local inner, c = mask_inlines(el.content)
      if c then el.content = inner; inlines[i] = el; changed = true end
    end
  end
  for _, rule in ipairs(text_rules) do
    local n
    inlines, n = replace_phrase(inlines, rule.find, rule.replace)
    if n > 0 then count.text[rule.find] = count.text[rule.find] + n; changed = true end
  end
  return inlines, changed
end

local function mask_text_block(el)
  if not masked or #text_rules == 0 then return nil end
  local inlines, changed = mask_inlines(el.content)
  if not changed then return nil end
  el.content = inlines
  return el
end

-- raw LaTeX written by R (tables, the abstract heading): \href, \url and the same phrases
local function mask_raw(el)
  if not masked or not is_tex(el) then return nil end
  local text, changed = el.text, false
  if #link_patterns > 0 and text:find('\\', 1, true) then
    text = text:gsub('\\href%s*(%b{})%s*(%b{})', function(a, b)
      local target, shown = a:sub(2, -2), b:sub(2, -2)
      local p = pattern_for(target)
      if not p then return nil end
      count.links[p] = count.links[p] + 1; changed = true
      if shows_address(shown, target, p) then return '{' .. link_text .. '}' end
      return b
    end)
    text = text:gsub('\\url%s*(%b{})', function(a)
      local p = pattern_for(a:sub(2, -2))
      if not p then return nil end
      count.links[p] = count.links[p] + 1; changed = true
      return '{' .. link_text .. '}'
    end)
  end
  for _, rule in ipairs(text_rules) do
    local n
    text, n = plain_replace(text, rule.find, '{' .. rule.replace .. '}')
    if n > 0 then count.text[rule.find] = count.text[rule.find] + n; changed = true end
  end
  if not changed then return nil end
  el.text = text
  return el
end

-- ---------------------------------------------------------------------------------------------

local function report(doc)
  if not masked then return nil end
  say('de-identified copy (mask: true)')
  for _, key in ipairs(section_order) do
    if count.sections[key] == 0 then
      say('WARNING: front-matter section not found, so not removed: ' .. sections[key])
    end
  end
  for _, r in ipairs(removed) do
    say(string.format('removed section "%s": %d block(s), %d word(s); it ended at %s', r.name, r.blocks, r.words,
      r.stop or 'the end of the document'))
    say('    heading found at: ' .. r.where)
    if #r.kinds > 0 then say('    taken out: ' .. table.concat(r.kinds, ' ')) end
    if r.words == 0 and r.raw == 0 then
      say(string.format('WARNING: the heading "%s" was removed but no text was removed with it; look for its text in the PDF', r.name))
    end
    if not r.stop then
      say(string.format('WARNING: section "%s" ran to the end of the document without reaching a heading or the table of contents; too much may have been removed', r.name))
    end
  end
  if count.abstract == 1 and count.advisor == 1 then
    say('abstract heading reduced to the title; advisor line removed')
  else
    say(string.format('WARNING: abstract heading rewritten %d time(s), advisor line removed %d time(s); expected 1 and 1',
      count.abstract, count.advisor))
  end
  for key in pairs(cite_keys) do
    if count.cites[key] == 0 then say('WARNING: masked-citations key never cited: ' .. key)
    else say(string.format('masked citation @%s: %d', key, count.cites[key])) end
  end
  for _, p in ipairs(link_patterns) do
    if count.links[p] == 0 then say('WARNING: mask-links entry matched no link: ' .. p)
    else say(string.format('links removed for "%s": %d', p, count.links[p])) end
  end
  for _, rule in ipairs(text_rules) do
    local n = count.text[rule.find]
    if rule.auto then
      if n > 0 then say(string.format('WARNING: a name was still in the text and was replaced %d time(s), so something that carries it was not removed: %s', n, rule.find)) end
    elseif n == 0 then say('WARNING: mask-text phrase not found: ' .. rule.find)
    else say(string.format('phrase replaced %d time(s): %s', n, rule.find)) end
  end
  -- the removed text must be gone from the whole document, raw LaTeX included
  if #keys > 0 then
    local parts = { stringify(doc.blocks) }
    doc:walk({
      RawBlock = function(el) if is_tex(el) then parts[#parts + 1] = el.text end end,
      RawInline = function(el) if is_tex(el) then parts[#parts + 1] = el.text end end,
    })
    local all = squash(table.concat(parts, ' '))
    local left = 0
    for _, k in ipairs(keys) do
      if all:find(k.key, 1, true) then
        left = left + 1
        say(string.format('WARNING: text of the removed section "%s" is still in the document; it begins: %s ...', k.section, k.start))
      end
      -- render-deidentified.sh looks for each of these in the text of the finished PDF
      say('check-absent ' .. k.key)
    end
    if left == 0 then say(string.format('the opening words of all %d removed blocks are gone from the document', #keys)) end
  end
  return nil
end

return {
  { Meta = read_meta },
  { Pandoc = sections_pass },
  { Blocks = abstract_pass },
  { Cite = mask_cite, Link = mask_link, RawBlock = mask_raw, RawInline = mask_raw,
    Para = mask_text_block, Plain = mask_text_block, Header = mask_text_block },
  { Pandoc = report },
}
