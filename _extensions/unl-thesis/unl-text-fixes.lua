-- unl-text-fixes.lua: no-break space after section signs; no final period in appendix figure titles.

local nbsp, periods = 0, 0

local function fix_inlines(inl)
  local changed = false
  for i = 1, #inl - 2 do
    local a, b, c = inl[i], inl[i + 1], inl[i + 2]
    if a.t == 'Str' and a.text:match('\u{00A7}$') and b.t == 'Space'
        and c.t == 'Str' and c.text:match('^%d') then
      inl[i + 1] = pandoc.Str('\u{00A0}')
      nbsp = nbsp + 1
      changed = true
    end
  end
  if changed then return inl end
  return nil
end

local function is_note(b)
  if (b.t ~= 'Para' and b.t ~= 'Plain') or #b.content == 0 then return false end
  local first = b.content[1]
  return first.t == 'Emph' and pandoc.utils.stringify(first):match('^Note%.') ~= nil
end

local function strip_period(inl)
  local last = inl[#inl]
  if last and last.t == 'Str' and last.text:match('[^%.]%.$') then
    last.text = last.text:sub(1, -2)
    periods = periods + 1
    return true
  end
  return false
end

local function app_id(id)
  return id ~= nil and id:match('^fig%-app') ~= nil
end

local function strip_blocks(blocks)
  local b = blocks[#blocks]
  if b and (b.t == 'Para' or b.t == 'Plain') and not is_note(b) then
    return strip_period(b.content)
  end
  return false
end

return {
  { Inlines = fix_inlines },
  {
    Figure = function(fig)
      local id = fig.identifier
      if (id == nil or id == '') and fig.content[1] and fig.content[1].content
          and fig.content[1].content[1] and fig.content[1].content[1].t == 'Image' then
        id = fig.content[1].content[1].identifier
      end
      if not app_id(id) then return nil end
      local changed = strip_blocks(fig.caption.long)
      fig:walk({ Image = function(img)
        if strip_period(img.caption) then changed = true end
        return img
      end })
      if changed then return fig end
      return nil
    end,
    Image = function(img)
      if app_id(img.identifier) and strip_period(img.caption) then return img end
      return nil
    end,
    Div = function(div)
      if app_id(div.identifier) and strip_blocks(div.content) then return div end
      return nil
    end,
  },
  {
    Pandoc = function()
      io.stderr:write(string.format('unl-text-fixes.lua: %d no-break spaces after section signs; %d final periods dropped from appendix figure titles\n',
        nbsp, periods))
      return nil
    end,
  },
}
