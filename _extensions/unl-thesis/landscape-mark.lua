-- landscape-mark.lua: claims .landscape divs before Quarto's built-in handler.

if not (FORMAT:match('latex') or FORMAT:match('docx')) then return {} end
return {{Div=function(div)
  if div.classes:includes('landscape') then
    div.classes = div.classes:map(function(c)
      return c == 'landscape' and 'unl-landscape' or c
    end)
    return div
  end
end}}
