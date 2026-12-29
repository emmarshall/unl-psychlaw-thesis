-- pdf-tables.lua: PDF dissAPA tables with the Note label in italics.

local latex = FORMAT:match('latex') ~= nil
if not latex then return {} end

local labels = 0

local function fix(el)
  if el.format ~= 'latex' and el.format ~= 'tex' then return nil end
  local text, n = el.text:gsub('(note{[^}]*}={)Note%. ', '%1\\textit{Note.} ')
  if n == 0 then return nil end
  labels = labels + n
  el.text = text
  return el
end

return {
  { RawBlock = fix, RawInline = fix },
  {
    Pandoc = function()
      io.stderr:write(string.format('pdf-tables.lua: %d table Note labels in italics\n', labels))
      return nil
    end,
  },
}
