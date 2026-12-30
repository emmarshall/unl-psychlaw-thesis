-- unl-apa-html.lua: HTML APA captions, with figure Notes under their caption.

if not FORMAT:match('html') then return {} end

local stringify = pandoc.utils.stringify
local labels, moved = 0, 0

local function is_note(b)
  if (b.t ~= 'Para' and b.t ~= 'Plain') or #b.content == 0 then return false end
  local first = b.content[1]
  return first.t == 'Emph' and stringify(first):match('^Note%.') ~= nil
end

local function raw_starts(b, prefix)
  return b and b.t == 'RawBlock' and b.format:match('html') and b.text:sub(1, #prefix) == prefix
end

local function split_caption(plain)
  local c = plain.content
  if #c < 4 or c[1].t ~= 'Str' or c[2].t ~= 'Str' or c[3].t ~= 'Str' or c[4].t ~= 'Str' then return false end
  if c[2].text ~= '\u{a0}' or c[4].text ~= ':' then return false end
  local label = pandoc.List({ c[1], c[2], c[3] })
  local i = 5
  if c[i] and c[i].t == 'Space' then i = i + 1 end
  local title = pandoc.List()
  for j = i, #c do title:insert(c[j]) end
  plain.content = pandoc.List({
    pandoc.Span(label, pandoc.Attr('', { 'apa-float-label' })),
    pandoc.LineBreak(),
    pandoc.Span(title, pandoc.Attr('', { 'apa-float-title' })),
  })
  labels = labels + 1
  return true
end

local function take_notes(blocks)
  local keep, notes = pandoc.List(), pandoc.List()
  for _, b in ipairs(blocks) do
    if is_note(b) then
      notes:insert(b)
    elseif b.t == 'Div' then
      local k, nn = take_notes(b.content)
      if #nn > 0 then b.content = k; notes:extend(nn) end
      if #nn == 0 or #k > 0 then keep:insert(b) end
    else
      keep:insert(b)
    end
  end
  return keep, notes
end

local function wrap_notes(blocks)
  local out, n = pandoc.List(), 0
  for _, b in ipairs(blocks) do
    if is_note(b) then
      out:insert(pandoc.Div({ b }, pandoc.Attr('', { 'apa-note' }))); n = n + 1
    elseif b.t == 'Div' and not b.classes:includes('apa-note') then
      local inner, m = wrap_notes(b.content)
      if m > 0 then b.content = inner; n = n + m end
      out:insert(b)
    else
      out:insert(b)
    end
  end
  return out, n
end

local function fix_float(div)
  if not div.classes:includes('quarto-float') then return nil end
  local changed = false
  for _, inner in ipairs(div.content) do
    if inner.t == 'Div' and inner.classes:includes('quarto-scaffold') then
      local blocks = inner.content
      local capdiv, capat
      for i, b in ipairs(blocks) do
        if b.t == 'Div' and raw_starts(b.content[1], '<figcaption') then capdiv, capat = b, i end
      end
      if capdiv then
        for _, cb in ipairs(capdiv.content) do
          if cb.t == 'Plain' or cb.t == 'Para' then
            if split_caption(cb) then changed = true end
            break
          end
        end
        if capdiv.content[1].text:find('quarto-float-caption-bottom', 1, true) then
          local before = pandoc.List()
          for i = 1, capat - 1 do before:insert(blocks[i]) end
          local kept, notes = take_notes(before)
          if #notes > 0 then
            local out = pandoc.List()
            out:extend(kept)
            out:insert(capdiv)
            out:insert(pandoc.Div(notes, pandoc.Attr('', { 'apa-note' })))
            for i = capat + 1, #blocks do out:insert(blocks[i]) end
            inner.content = out
            moved = moved + #notes
            changed = true
          end
        else
          local wrapped, m = wrap_notes(blocks)
          if m > 0 then inner.content = wrapped; moved = moved + m; changed = true end
        end
      end
    end
  end
  if changed then return div end
end

return {
  { Div = fix_float },
  {
    Pandoc = function()
      io.stderr:write(string.format('unl-apa-html.lua: %d captions set APA style; %d figure Notes set flush left (under a caption below the figure)\n', labels, moved))
      return nil
    end,
  },
}
