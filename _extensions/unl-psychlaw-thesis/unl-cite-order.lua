-- unl-cite-order.lua: puts the citations in each parenthetical group in APA order before citeproc
-- runs, so pandoc 3.6 (Quarto 1.8) and 3.10 (Quarto 1.10) print the same order. A citation with a
-- prefix ("see also", "cf.") starts a new run and stays first in it; the rest of each run is sorted
-- by the CSL's own citation sort.

local function read(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return s
end

local function probe_csl(meta)
  if not meta.csl then return nil end
  local s = read(pandoc.utils.stringify(meta.csl))
  if not s then return nil end
  local out, n = s:gsub("(<citation[^>]*>)(.-)</citation>", function(open, inner)
    local sort = inner:match("<sort>.-</sort>")
    if not sort then return nil end
    return open:gsub('%s+collapse="[^"]*"', "") .. sort
      .. '<layout delimiter="|"><text variable="citation-key"/></layout></citation>'
  end)
  if n ~= 1 then return nil end
  local base = os.tmpname()
  local path = base .. ".csl"
  local f = io.open(path, "w")
  if not f then os.remove(base); return nil end
  f:write(out)
  f:close()
  return path, base
end

local function runs(cits)
  local out, cur = {}, {}
  for i, c in ipairs(cits) do
    if #c.prefix > 0 and #cur > 0 then
      out[#out + 1] = cur
      cur = {}
    end
    cur[#cur + 1] = i
  end
  if #cur > 0 then out[#out + 1] = cur end
  return out
end

function Pandoc(doc)
  local known = {}
  for _, r in ipairs(pandoc.utils.references(doc)) do known[r.id] = true end
  local jobs, probe = {}, {}
  doc:walk {
    Cite = function(el)
      local cits = el.citations
      if #cits < 2 then return nil end
      for _, c in ipairs(cits) do
        if c.mode ~= "NormalCitation" or not known[c.id] then return nil end
      end
      for _, run in ipairs(runs(cits)) do
        if #run >= 2 then
          local plain = {}
          for _, i in ipairs(run) do plain[#plain + 1] = pandoc.Citation(cits[i].id, "NormalCitation") end
          jobs[#jobs + 1] = run
          probe[#probe + 1] = pandoc.Para { pandoc.Cite({ pandoc.Str("x") }, plain) }
        end
      end
    end
  }
  if #jobs == 0 then return nil end
  local csl, base = probe_csl(doc.meta)
  if not csl then
    io.stderr:write("unl-cite-order.lua: could not read the CSL; citation order left as written\n")
    return nil
  end
  local meta = {}
  for key, v in pairs(doc.meta) do meta[key] = v end
  meta.csl = csl
  meta["suppress-bibliography"] = true
  meta["link-citations"] = false
  meta.nocite = nil
  local ok, res = pcall(pandoc.utils.citeproc, pandoc.Pandoc(probe, meta))
  os.remove(csl)
  os.remove(base)
  if not ok then
    io.stderr:write("unl-cite-order.lua: citeproc failed; citation order left as written\n")
    return nil
  end
  local orders = {}
  for _, b in ipairs(res.blocks) do
    if b.t == "Para" then orders[#orders + 1] = pandoc.utils.stringify(b) end
  end
  if #orders ~= #jobs then return nil end
  local k, changed = 0, 0
  doc = doc:walk {
    Cite = function(el)
      local cits = el.citations
      if #cits < 2 then return nil end
      for _, c in ipairs(cits) do
        if c.mode ~= "NormalCitation" or not known[c.id] then return nil end
      end
      local new = {}
      for _, run in ipairs(runs(cits)) do
        if #run >= 2 then
          k = k + 1
          local used, sorted = {}, {}
          for key in orders[k]:gmatch("[^|]+") do
            for _, i in ipairs(run) do
              if not used[i] and cits[i].id == key then used[i] = true; sorted[#sorted + 1] = i; break end
            end
          end
          if #sorted ~= #run then sorted = run end
          local head = run[1]
          if #cits[head].prefix > 0 and sorted[1] ~= head then
            local rest = { head }
            for _, i in ipairs(sorted) do if i ~= head then rest[#rest + 1] = i end end
            sorted = rest
            local keys = {}
            for _, c in ipairs(cits) do keys[#keys + 1] = (#c.prefix > 0 and (pandoc.utils.stringify(c.prefix) .. " ") or "") .. "@" .. c.id end
            io.stderr:write("unl-cite-order.lua: check [" .. table.concat(keys, "; ") .. "]: \""
              .. pandoc.utils.stringify(cits[head].prefix) .. "\" is not on the first citation alphabetically in its group\n")
          end
          for _, i in ipairs(sorted) do new[#new + 1] = cits[i] end
        else
          new[#new + 1] = cits[run[1]]
        end
      end
      for i, c in ipairs(new) do if c ~= cits[i] then changed = changed + 1; break end end
      el.citations = new
      return el
    end
  }
  io.stderr:write(string.format("unl-cite-order.lua: %d citation groups put in APA order\n", changed))
  return doc
end
