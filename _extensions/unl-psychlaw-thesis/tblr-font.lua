-- tblr-font.lua: PDF tables: merges repeated font= keys in a tabularray cell spec (tinytable 0.15 and
-- earlier write bold and size as two keys and tabularray keeps only the last), so bold headings stay bold.

local function split_top(s)
  local parts, cur, depth = {}, {}, 0
  for i = 1, #s do
    local ch = s:sub(i, i)
    if ch == "{" then depth = depth + 1 elseif ch == "}" then depth = depth - 1 end
    if ch == "," and depth == 0 then
      parts[#parts + 1] = table.concat(cur)
      cur = {}
    else
      cur[#cur + 1] = ch
    end
  end
  parts[#parts + 1] = table.concat(cur)
  return parts
end

local merged = 0

local function merge(keys)
  if select(2, keys:gsub("font%s*=", "")) < 2 then return nil end
  local parts, fonts, out, at, lead = split_top(keys), {}, {}, nil, ""
  for _, p in ipairs(parts) do
    local ws, v = p:match("^(%s*)font%s*=%s*(.-)%s*$")
    if v then
      fonts[#fonts + 1] = v
      if not at then at = #out + 1; lead = ws; out[at] = "" end
    else
      out[#out + 1] = p
    end
  end
  if #fonts < 2 then return nil end
  out[at] = lead .. "font=" .. table.concat(fonts, " ")
  merged = merged + 1
  return table.concat(out, ",")
end

local function fix(s)
  return (s:gsub("%b{}", function(g)
    local inner = fix(g:sub(2, -2))
    return "{" .. (merge(inner) or inner) .. "}"
  end))
end

local function raw(el)
  if (el.format == "latex" or el.format == "tex") and el.text:find("font%s*=") and el.text:find("tblr") then
    local t = fix(el.text)
    if t ~= el.text then
      el.text = t
      return el
    end
  end
end

return {
  { RawBlock = raw, RawInline = raw },
  { Pandoc = function() if merged > 0 then io.stderr:write(string.format("tblr-font.lua: %d table cells given one font setting\n", merged)) end end },
}
