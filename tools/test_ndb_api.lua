--[[
Logic-level test for NameDB's Achaea API lookups:
`src/scripts/svo (namedb)/NameDB/ndb.downloaded_file.lua` (the queue, the
parser, the download handlers and the online poll) and `ndb.apievents.lua`
(what feeds names to it), plus ndb.updatebyhonors, ndb.honors_next,
ndb.cancelhonors and ndb.finished_honors from `ndb_main_code.lua`, which make
HONORS the second step after the API. Also the `ndb update unranked` alias,
whois on a name NameDB doesn't know (`ndb.aliases.lua`), turning vconfig
ndbapi back on (`ndb.configs.lua`), the Immortal HONORS trigger's guard, and
`ndb.init.lua`'s synchronous pragma and its column upgrades for an old
database.

The two API files run whole, the honours functions are extracted by anchor
text, and the other files run whole, all in a stub Mudlet: downloadFile records requests, the test
answers them through ndb.downloaded_file, tempTimer timers fire when the test
says so, and the database is a table. So it is what ships, and it proves
nothing about Mudlet's download events, the game or the API itself. The
replies are shaped like real ones from api.achaea.com (2026-11-07), with
invented names.

Run: lua tools/test_ndb_api.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local DIR = "src/scripts/svo (namedb)/NameDB/"

local function read_file(path)
  local f, err = io.open(path, "r")
  if not f then error("cannot open " .. path .. ": " .. tostring(err)) end
  local data = f:read("*a")
  f:close()
  return (data:gsub("\r\n", "\n"))
end

local function extract(source, start_anchor, path)
  local s = source:find(start_anchor, 1, true)
  local e = s and source:find("\nend\n", s, true)
  if not (s and e) then error(start_anchor .. " not found in " .. path .. " - update this test's anchor") end
  return source:sub(s, e + 4)
end

local apisrc = read_file(DIR .. "ndb.downloaded_file.lua")
local eventsrc = read_file(DIR .. "ndb.apievents.lua")
local mainsrc = read_file(DIR .. "ndb_main_code.lua")
local honorsblock = extract(mainsrc, "function ndb.updatebyhonors()", DIR .. "ndb_main_code.lua")
  .. extract(mainsrc, "function ndb.honors_next(argument)", DIR .. "ndb_main_code.lua")
  .. extract(mainsrc, "function ndb.cancelhonors(quietly)", DIR .. "ndb_main_code.lua")
  .. extract(mainsrc, "function ndb.finished_honors(event, name, type)", DIR .. "ndb_main_code.lua")

-- Mudlet's own string:title
function string.title(self) return (self:gsub("^%l", string.upper, 1)) end

-- A small JSON reader, enough for the API's replies.
local function json_decode(s)
  local pos = 1
  local function ws() pos = s:find("[^ \t\r\n]", pos) or #s + 1 end
  local value
  local function str()
    local out = {}
    pos = pos + 1
    while true do
      local c = s:sub(pos, pos)
      if c == "" then error("unterminated string") end
      if c == '"' then pos = pos + 1 break end
      if c == "\\" then
        local e = s:sub(pos + 1, pos + 1)
        out[#out + 1] = ({n = "\n", t = "\t", r = "\r", b = "\b", f = "\f"})[e] or e
        pos = pos + 2
      else
        out[#out + 1] = c
        pos = pos + 1
      end
    end
    return table.concat(out)
  end
  function value()
    ws()
    local c = s:sub(pos, pos)
    if c == "{" then
      local t = {}
      pos = pos + 1
      ws()
      if s:sub(pos, pos) == "}" then pos = pos + 1 return t end
      while true do
        ws()
        local k = str()
        ws()
        if s:sub(pos, pos) ~= ":" then error("expected : at " .. pos) end
        pos = pos + 1
        t[k] = value()
        ws()
        local d = s:sub(pos, pos)
        pos = pos + 1
        if d == "}" then return t end
        if d ~= "," then error("expected , or } at " .. pos) end
      end
    elseif c == "[" then
      local t = {}
      pos = pos + 1
      ws()
      if s:sub(pos, pos) == "]" then pos = pos + 1 return t end
      while true do
        t[#t + 1] = value()
        ws()
        local d = s:sub(pos, pos)
        pos = pos + 1
        if d == "]" then return t end
        if d ~= "," then error("expected , or ] at " .. pos) end
      end
    elseif c == '"' then
      return str()
    elseif s:find("^true", pos) then pos = pos + 4 return true
    elseif s:find("^false", pos) then pos = pos + 5 return false
    elseif s:find("^null", pos) then pos = pos + 4 return nil
    else
      local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      if not num or num == "" then error("bad JSON at " .. pos) end
      pos = pos + #num
      return tonumber(num)
    end
  end
  local v = value()
  ws()
  if pos <= #s then error("trailing JSON at " .. pos) end
  return v
end

local checks, failures = 0, {}
local function ok(cond, label)
  checks = checks + 1
  if not cond then failures[#failures + 1] = label end
end
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

-- Replies shaped like the API's, names invented.
local function reply(fields)
  local base = {name = "", fullname = "", city = "", house = "", level = "", class = "",
    mob_kills = "", player_kills = "", xp_rank = "", explorer_rank = ""}
  for k, v in pairs(fields) do base[k] = v end
  local order = {"name", "fullname", "city", "house", "level", "class", "mob_kills", "player_kills", "xp_rank", "explorer_rank"}
  local parts = {}
  for _, k in ipairs(order) do parts[#parts + 1] = string.format('"%s":"%s"', k, base[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end
local GOD = reply({name = "Testgod", fullname = "Testgod, the Unmaker"})
local GUIDE = reply({name = "Testguide", fullname = "Testguide, the Guide", city = "(none)", house = "(none)",
  level = "94", mob_kills = "457", player_kills = "0", xp_rank = "0", explorer_rank = "1161"})
local function mortal(name, extra)
  local f = {name = name, fullname = "Sir " .. name .. ", Tester", city = "eleusis", house = "savants",
    level = "157", class = "serpent", mob_kills = "1086k", player_kills = "4389", xp_rank = "12", explorer_rank = "93"}
  for k, v in pairs(extra or {}) do f[k] = v end
  return reply(f)
end

-- One fresh stub world, with the real files loaded into it.
local function world()
  local w = {now = 1000000, timers = {}, nexttimer = 0, requests = {}, files = {}, events = {},
    echoes = {}, cechoes = {}, people = {}, honored = {}}

  local function load_into(src, name, env)
    local chunk, err
    if setfenv then
      chunk, err = loadstring(src, name)
      if chunk then setfenv(chunk, env) end
    else
      chunk, err = load(src, name, "t", env)
    end
    if not chunk then error("could not load " .. name .. ": " .. tostring(err)) end
    chunk()
  end

  local people = w.people
  local dbstub = {}
  function dbstub:eq(field, value) return {field = field, value = value} end
  function dbstub:merge_unique(_, list)
    for _, rec in ipairs(list) do
      local row = people[rec.name]
      if not row then
        row = {name = rec.name, city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
        people[rec.name] = row
      end
      for k, v in pairs(rec) do row[k] = v end
    end
  end
  -- one db:eq query, as the ndb update unranked alias asks; anything else is
  -- every non-immortal with xp_rank -1, which is all updatebyhonors asks for
  function dbstub:fetch(_, query)
    local rows = {}
    for _, row in pairs(people) do
      if query then
        if row[query.field] == query.value then rows[#rows + 1] = row end
      elseif row.immortal ~= 1 and row.xp_rank == -1 then
        rows[#rows + 1] = row
      end
    end
    table.sort(rows, function(a, b) return a.name < b.name end)
    return rows
  end
  function dbstub:AND() end
  function dbstub:not_eq() end
  function dbstub:delete() end

  local svo = {conf = {ndbapi = true}, me = {name = "Myself"}, bals = {equilibrium = true}}
  function svo.echof(fmt, ...) w.echoes[#w.echoes + 1] = string.format(fmt, ...) end
  function svo.echofn(fmt, ...) w.echoes[#w.echoes + 1] = string.format(fmt, ...) end
  function svo.oneconcat(t) local k = {} for n in pairs(t) do k[#k + 1] = n end table.sort(k) return table.concat(k, ", ") end
  svo.getDefaultColorNums = {0, 0, 0}
  function svo.showprompt() end
  function svo.getDefaultColor() return "" end
  function svo.deleteLineP() end
  svo.options = {}
  svo.config = {setoption = function(name, option) svo.options[name] = option end}

  local ndb = {db = {people = {api_checked = "api_checked", name = "name", immortal = "immortal", xp_rank = "xp_rank"}},
    valid = {cities = {}}}
  function ndb.getname(name) return people[name] end
  function ndb.exists(name) return people[name] ~= nil end
  function ndb.fixed_set(field, value, query) if people[query.value] then people[query.value][field] = value end end
  function ndb.honors(name) w.honored[#w.honored + 1] = name end
  function ndb.showhonorswindow() end
  function ndb.hidehonorswindow() end
  function ndb.getclasses() return {} end

  local gmcp = {}
  local env = {
    ndb = ndb, svo = svo, gmcp = gmcp, db = dbstub,
    getMudletHomeDir = function() return "C:/home" end,
    lfs = {attributes = function() return true end, mkdir = function() end},
    tempTimer = function(seconds, fn)
      w.nexttimer = w.nexttimer + 1
      w.timers[w.nexttimer] = {at = w.now + seconds, fn = fn, seconds = seconds}
      return w.nexttimer
    end,
    killTimer = function(id) w.timers[id] = nil end,
    downloadFile = function(file, url) w.requests[#w.requests + 1] = {file = file, url = url} end,
    raiseEvent = function(...) w.events[#w.events + 1] = table.concat({...}, "|") end,
    yajl = {to_value = json_decode},
    io = {open = function(file)
      local content = w.files[file]
      if not content then return nil end
      return {read = function() return content end, close = function() end}
    end},
    os = {time = function() return w.now end, remove = function(file) w.files[file] = nil end},
    echo = function() end, setFgColor = function() end, setUnderline = function() end, echoLink = function() end,
    cecho = function(s) w.cechoes[#w.cechoes + 1] = s end, fg = function() end, resetFormat = function() end,
    deselect = function() end, disableTrigger = function() end,
    seconds2human = function(s) return 0, 0, s end,
    table = setmetatable({size = function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end},
      {__index = table}),
    unpack = unpack or table.unpack,
  }
  setmetatable(env, {__index = _G})
  load_into(apisrc, "ndb.downloaded_file", env)
  load_into(eventsrc, "ndb.apievents", env)
  load_into(honorsblock, "honors functions", env)

  w.ndb, w.svo, w.gmcp, w.api, w.db = ndb, svo, gmcp, ndb.api, dbstub
  -- runs another shipped file in this world
  function w.load(src, name) load_into(src, name, env) end

  -- the requests not answered yet, as names (or "online")
  function w.pending()
    local out = {}
    for slot, entry in pairs(ndb.api.inflight) do
      out[#out + 1] = slot:match("/([%w]+)%.json$")
    end
    table.sort(out)
    return table.concat(out, ",")
  end
  function w.file(name) return "C:/home/svo/namedb/api/" .. name .. ".json" end
  function w.answer(name, body)
    w.files[w.file(name)] = body
    ndb.downloaded_file("sysDownloadDone", w.file(name))
  end
  function w.fail(name, message)
    ndb.downloaded_file("sysDownloadError", message, w.file(name))
  end
  -- fires the timer that holds lookups back, if any
  function w.resume()
    local id = ndb.api.resume
    if not id or not w.timers[id] then return false end
    local t = w.timers[id]
    w.timers[id] = nil
    w.now = t.at
    t.fn()
    return true
  end
  function w.requested(url_part)
    local n = 0
    for _, r in ipairs(w.requests) do if r.url:find(url_part, 1, true) then n = n + 1 end end
    return n
  end
  return w
end

-- 1. The parser on each kind of reply.
do
  local w = world()
  local rec = w.ndb.api_record("Testgod", json_decode(GOD))
  eq(rec.immortal, 1, "a god (empty level) is immortal")
  eq(rec.title, "Testgod, the Unmaker", "and keeps the full title")
  eq(rec.city, nil, "and gets no city from a reply that has none")

  rec = w.ndb.api_record("Testguide", json_decode(GUIDE))
  eq(rec.immortal, 1, "a Guide (no class, \"<name>, the Guide\") is immortal")

  local hidden
  rec, hidden = w.ndb.api_record("Testmortal", json_decode(mortal("Testmortal")))
  eq(rec.immortal, nil, "a mortal's reply leaves immortal alone")
  eq(rec.city, "Eleusis", "city is title-cased")
  eq(rec.guild, "Savants", "house is title-cased")
  eq(rec.class, "serpent", "class is kept lower-case")
  eq(rec.level, 157, "level is a number")
  eq(rec.dragon, 1, "a level over 98 is a dragon")
  eq(rec.xp_rank, nil, "xp_rank is never written: it marks who HONORS hasn't seen")
  eq(rec.api_checked, w.now, "the lookup time is recorded")
  eq(hidden, false, "a city given isn't hidden")

  rec = w.ndb.api_record("Testmortal", json_decode(mortal("Testmortal", {level = "60"})))
  eq(rec.dragon, 0, "a level under 99 isn't a dragon")

  rec, hidden = w.ndb.api_record("Testmortal", json_decode(mortal("Testmortal", {city = "(hidden)", house = "(hidden)"})))
  eq(rec.city, nil, "a hidden city leaves the known city alone")
  eq(rec.guild, nil, "a hidden house leaves the known house alone")
  eq(hidden, true, "and is reported as hidden")

  rec = w.ndb.api_record("Testmortal", json_decode(mortal("Testmortal", {city = "(none)", house = "(none)"})))
  eq(rec.city, "rogue", "no city is a rogue")
  eq(rec.guild, "", "no house clears the house")

  rec = w.ndb.api_record("Testmortal", json_decode(mortal("Testmortal", {city = "underworld"})))
  eq(rec.city, "Undead", "the underworld is the Undead")

  rec = w.ndb.api_record("Testmortal", json_decode(mortal("Testmortal", {fullname = "Testmortal, the Guide"})))
  eq(rec.immortal, nil, "a player titled the Guide, with a class, stays mortal")
end

-- 2. The queue: four in flight, the rest wait, one answer starts the next.
do
  local w = world()
  local names = {"Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot"}
  for _, n in ipairs(names) do w.ndb.lookup(n) end
  eq(#w.requests, 4, "six lookups send four requests at once")
  eq(w.pending(), "Alpha,Bravo,Charlie,Delta", "the first four, in order")
  w.answer("Alpha", mortal("Alpha"))
  eq(#w.requests, 5, "an answer starts the next")
  eq(w.pending(), "Bravo,Charlie,Delta,Echo", "which is the fifth")
  eq(w.people.Alpha and w.people.Alpha.city, "Eleusis", "the answer is merged into the database")
  eq(w.people.Alpha.xp_rank, -1, "and leaves xp_rank at -1 for HONORS")
  ok(w.events[#w.events] == "NameDB got API data|Alpha", "and raises NameDB got API data with the name")
  for _, n in ipairs({"Bravo", "Charlie", "Delta", "Echo"}) do w.answer(n, mortal(n)) end
  w.answer("Foxtrot", mortal("Foxtrot"))
  eq(#w.requests, 6, "every name is asked about exactly once")
  eq(w.pending(), "", "and nothing is left in flight")
end

-- 3. Asking twice, freshness, force, and names that aren't names.
do
  local w = world()
  w.ndb.lookup("Alpha")
  w.ndb.lookup("alpha")
  eq(#w.requests, 1, "a name waiting or in flight isn't asked about twice, whatever its case")
  w.answer("Alpha", mortal("Alpha"))
  w.ndb.lookup("Alpha")
  eq(#w.requests, 1, "a name looked up today isn't asked about again")
  w.ndb.lookup("Alpha", true)
  eq(#w.requests, 2, "unless forced")
  w.answer("Alpha", mortal("Alpha"))
  w.now = w.now + 25 * 60 * 60
  w.ndb.lookup("Alpha")
  eq(#w.requests, 3, "and a day later it is asked about again")
  w.answer("Alpha", mortal("Alpha"))

  for _, bad in ipairs({"Al", "Two words", "x1", "", "Myself", "Aine, the Sheriff"}) do w.ndb.lookup(bad) end
  w.ndb.lookup(nil)
  w.ndb.lookup({})
  eq(#w.requests, 3, "short names, several words, non-letters, nothing and yourself aren't asked about")

  w.svo.conf.ndbapi = false
  w.ndb.lookup("Bravo")
  eq(#w.requests, 3, "with vconfig ndbapi off nothing is asked")
end

-- 4. "Character not found" is an answer, not an outage.
do
  local w = world()
  w.people.Gone = {name = "Gone", city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
  w.ndb.lookup("Gone")
  w.ndb.lookup("Nobody")
  w.fail("Gone", "Error transferring http://api.achaea.com/characters/Gone.json - server replied: Forbidden")
  w.fail("Nobody", "Error transferring http://api.achaea.com/characters/Nobody.json - server replied: Forbidden")
  eq(w.api.errors, 0, "a 403 doesn't count as an error")
  eq(w.api.resume, nil, "and doesn't hold lookups back")
  eq(w.people.Gone.api_checked, w.now, "a known name is marked as checked")
  eq(w.people.Nobody, nil, "an unknown one isn't added to the database")
  w.ndb.lookup("Gone")
  w.ndb.lookup("Nobody")
  eq(#w.requests, 2, "neither is asked about again the same day")
end

-- 4b. Only the API's own reply counts as "no such character". A host that
-- can't be reached is an outage, and recording it as an answer would mark
-- every queued name checked.
do
  local w = world()
  w.ndb.lookup("Alpha")
  w.fail("Alpha", "Host api.achaea.com not found")
  eq(w.api.notfound.Alpha, nil, "a DNS failure (\"Host ... not found\") isn't an answer about the name")
  eq(w.api.errors, 1, "it counts as a failure")
  ok(w.api.resume ~= nil, "and holds lookups back")

  w = world()
  w.ndb.lookup("Alpha")
  w.fail("Alpha", "Connection refused")
  eq(w.api.notfound.Alpha, nil, "a refused connection isn't an answer either")
  eq(w.api.errors, 1, "and counts")

  w = world()
  w.ndb.lookup("Alpha")
  w.fail("Alpha", "Error transferring http://api.achaea.com/characters/Alpha.json - server replied: Not Found")
  ok(w.api.notfound.Alpha ~= nil, "a 404 from the API (\"server replied: Not Found\") is an answer")
  eq(w.api.errors, 0, "and not an error")

  w = world()
  w.ndb.lookup("Alpha")
  w.ndb.downloaded_file("sysDownloadError", "Error transferring http://api.achaea.com/characters/Alpha.json - server replied: Forbidden",
    w.file("Alpha"), "http://api.achaea.com/characters/Alpha.json")
  ok(w.api.notfound.Alpha ~= nil, "a 403 is an answer even with the url as a further argument")

  w = world()
  w.ndb.lookup("Alpha")
  w.fail("Alpha", "Error transferring http://api.achaea.com/characters/Alpha.json - server replied: Internal Server Error")
  eq(w.api.notfound.Alpha, nil, "a 500 isn't an answer")
  eq(w.api.errors, 1, "it counts as a failure")
end

-- 5. Outages back off, count once per pause, and stop after five.
do
  local w = world()
  for _, n in ipairs({"Alpha", "Bravo", "Charlie", "Delta", "Echo"}) do w.ndb.lookup(n) end
  w.fail("Alpha", "Connection refused")
  eq(w.api.errors, 1, "a failure counts")
  ok(w.api.resume ~= nil, "and holds lookups back")
  eq(w.timers[w.api.resume] and w.timers[w.api.resume].seconds, 30, "for 30 seconds the first time")
  w.fail("Bravo", "Connection refused")
  w.fail("Charlie", "Connection refused")
  eq(w.api.errors, 1, "failures during the pause don't count again")
  w.ndb.lookup("Foxtrot")
  eq(#w.requests, 4, "nothing new is sent during the pause")

  local waits = {30}
  for round = 2, 4 do
    w.resume()
    -- a different name each round: a name that failed too often is dropped
    local names = {}
    for n in w.pending():gmatch("%w+") do names[#names + 1] = n end
    if round == 2 then
      local again = {}
      for _, n in ipairs(names) do again[n] = true end
      ok(again.Bravo and again.Charlie, "the names that failed during the pause are asked again after it")
    end
    w.fail(names[round - 1], "Connection refused")
    waits[#waits + 1] = w.timers[w.api.resume] and w.timers[w.api.resume].seconds
  end
  eq(table.concat(waits, ","), "30,60,120,240", "each pause doubles")
  w.resume()
  local names = {}
  for n in w.pending():gmatch("%w+") do names[#names + 1] = n end
  w.fail(names[4], "Connection refused")
  eq(w.api.stopped, true, "the fifth failure in a row stops lookups")
  ok(#w.echoes == 1 and w.echoes[1]:find("5 times in a row", 1, true), "and says so once")
  -- the requests still in flight when lookups stopped fail too
  for name in w.pending():gmatch("%w+") do w.fail(name, "Connection refused") end
  eq(#w.echoes, 1, "and the requests still in flight failing don't say it again")
  eq(w.api.errors, 5, "or count")
  local before = #w.requests
  w.ndb.lookup("Golf")
  eq(#w.requests, before, "so new lookups are ignored")

  w.ndb.apievents("gmcp.Char.Name")
  eq(w.api.stopped, nil, "logging in again lets lookups start over")
  eq(w.api.errors, 0, "with the error count cleared")
end

-- 6. A request that never finishes is given up, and a success clears the count.
do
  local w = world()
  w.ndb.lookup("Alpha")
  local entry = w.api.inflight[w.file("Alpha")]
  ok(entry and w.timers[entry.timer], "each request has a timeout")
  local t = w.timers[entry.timer]
  w.timers[entry.timer] = nil
  t.fn()
  eq(w.pending(), "", "a timeout frees the slot")
  eq(w.api.errors, 1, "and counts as a failure")
  w.resume()
  eq(w.pending(), "Alpha", "the name is asked about again after the pause")
  w.answer("Alpha", mortal("Alpha"))
  eq(w.api.errors, 0, "a good answer clears the error count")

  w.ndb.lookup("Bravo")
  w.answer("Bravo", "<!DOCTYPE html><html>Internal error</html>")
  eq(w.api.errors, 1, "a reply that isn't JSON counts as a failure")
end

-- 7. Downloads that aren't NameDB's are left alone.
do
  local w = world()
  w.ndb.lookup("Alpha")
  w.files["C:/home/other.mpackage"] = "zip"
  w.ndb.downloaded_file("sysDownloadDone", "C:/home/other.mpackage")
  w.ndb.downloaded_file("sysDownloadError", "Not Found", "C:/home/other.mpackage")
  eq(w.files["C:/home/other.mpackage"], "zip", "another package's file isn't read or removed")
  eq(w.pending(), "Alpha", "and NameDB's own request is untouched")
  eq(w.api.errors, 0, "and nothing counts as an error")
  w.files["C:\\home\\svo\\namedb\\api\\Alpha.json"] = mortal("Alpha")
  w.ndb.downloaded_file("sysDownloadDone", "C:\\home\\svo\\namedb\\api\\Alpha.json")
  eq(w.pending(), "", "a path with backslashes still matches its request")
  eq(w.people.Alpha and w.people.Alpha.city, "Eleusis", "and its reply is read")
end

-- 8. The hourly ceiling.
do
  local w = world()
  w.api.hourlycap = 3
  for _, n in ipairs({"Alpha", "Bravo", "Charlie", "Delta"}) do w.ndb.lookup(n) end
  eq(#w.requests, 3, "no more than the ceiling is sent in an hour")
  ok(w.echoes[1] and w.echoes[1]:find("this hour", 1, true), "and NameDB says it's waiting")
  for _, n in ipairs({"Alpha", "Bravo", "Charlie"}) do w.answer(n, mortal(n)) end
  eq(#w.requests, 3, "answers don't get round it")
  w.resume()
  eq(#w.requests, 4, "the next hour carries on")
  eq(#w.echoes, 1, "and the message was given once")
end

-- 9. Login starts the poll of who is online; the poll looks up who isn't fresh.
do
  local w = world()
  w.ndb.apievents("gmcp.Char.Name")
  local start
  for id, t in pairs(w.timers) do if t.seconds == 5 then start = id end end
  ok(start, "login waits a moment before the first poll")
  local t = w.timers[start]
  w.timers[start] = nil
  t.fn()
  eq(w.requested("characters.json"), 1, "then fetches who is online")
  local repeats = 0
  for _, tm in pairs(w.timers) do if tm.seconds == 600 then repeats = repeats + 1 end end
  eq(repeats, 1, "and schedules the next poll in ten minutes")

  w.people.Fresh = {name = "Fresh", city = "Eleusis", immortal = 0, xp_rank = -1, api_checked = w.now}
  w.answer("online", '{"count":3,"characters":[{"uri":"https://api.achaea.com/characters/alpha.json","name":"Alpha"},'
    .. '{"uri":"https://api.achaea.com/characters/fresh.json","name":"Fresh"},'
    .. '{"uri":"https://api.achaea.com/characters/bravo.json","name":"Bravo"}]}')
  eq(w.pending(), "Alpha,Bravo", "everyone online who wasn't checked today is looked up")
  ok(w.api.seen.Fresh, "and the fresh one still counts as seen this session")

  w.api.poll()
  eq(w.requested("characters.json"), 2, "the next poll asks again")
  w.api.poll()
  eq(w.requested("characters.json"), 2, "but not while the last one is still in flight")
  w.answer("online", '{"count":0,"characters":[]}')
  w.ndb.apievents("sysDisconnectionEvent")
  w.api.poll()
  eq(w.requested("characters.json"), 2, "and not while disconnected")
end

-- 10. The people the game shows you.
do
  local w = world()
  w.gmcp.Room = {Players = {{name = "Alpha", fullname = "Alpha the Tester"}, {name = "Myself", fullname = "Me"}}}
  w.ndb.apievents("gmcp.Room.Players")
  w.gmcp.Room.AddPlayer = {name = "Bravo", fullname = "Bravo the Tester"}
  w.ndb.apievents("gmcp.Room.AddPlayer")
  w.gmcp.Comm = {Channel = {Text = {channel = "ct", talker = "Charlie", text = "hi"}}}
  w.ndb.apievents("gmcp.Comm.Channel.Text")
  w.ndb.apievents("NameDB saw list name", "Delta")
  eq(w.pending(), "Alpha,Bravo,Charlie,Delta", "room, arrivals, channel talkers and list names are looked up")
  w.gmcp.Room.Players = "garbage"
  w.ndb.apievents("gmcp.Room.Players")
  w.gmcp.Comm.Channel.Text = nil
  w.ndb.apievents("gmcp.Comm.Channel.Text")
  eq(#w.requests, 4, "and malformed GMCP is ignored")
end

-- 11. A reply never takes divinity away.
do
  local w = world()
  w.people.Joan = {name = "Joan", city = "rogue", immortal = 1, xp_rank = -1, api_checked = 0}
  w.ndb.lookup("Joan")
  w.answer("Joan", mortal("Joan"))
  eq(w.people.Joan.immortal, 1, "someone HONORS marked immortal stays immortal")
  w.ndb.lookup("Testgod")
  w.answer("Testgod", GOD)
  eq(w.people.Testgod.immortal, 1, "a god the API reports is added as immortal")
end

-- 12. HONORS after the API: the people seen this session, hidden cities first.
do
  local w = world()
  w.svo.conf.usehonors, w.svo.conf.autocheck = true, false
  for _, n in ipairs({"Alpha", "Bravo", "Charlie"}) do
    w.people[n] = {name = n, city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
  end
  w.ndb.known = {Alpha = true, Bravo = true, Charlie = true} -- all in the database at load
  w.api.seen.Bravo, w.api.seen.Charlie = true, true
  w.ndb.updatebyhonors()
  eq(w.svo.oneconcat(w.ndb.honorslist), "Bravo, Charlie", "with the API on, HONORS is kept to the people seen")

  w.ndb.honorseveryone = true
  w.ndb.updatebyhonors()
  eq(w.svo.oneconcat(w.ndb.honorslist), "Alpha, Bravo, Charlie", "ndb update all gets everyone")
  w.ndb.honorseveryone = nil

  w.svo.conf.ndbapi = false
  w.ndb.updatebyhonors()
  eq(w.svo.oneconcat(w.ndb.honorslist), "Alpha, Bravo, Charlie", "with the API off, as before: everyone")
  w.svo.conf.ndbapi = true

  w.svo.conf.autocheck = true
  w.ndb.honorslist = {Bravo = true, Charlie = true}
  w.api.hiddencity.Charlie = true
  w.ndb.honors_next()
  eq(w.honored[1], "Charlie", "someone whose city the API hides is honored first")
  w.ndb.honors_next()
  eq(w.honored[2], "Bravo", "then the rest")
end

-- 12b. A name refused because lookups are stopped still reaches HONORS.
do
  local w = world()
  w.svo.conf.usehonors, w.svo.conf.autocheck = true, false
  w.ndb.known = {}
  w.api.stopped = true
  w.people.Newcomer = {name = "Newcomer", city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
  w.ndb.lookup("Newcomer")
  eq(#w.requests, 0, "with lookups stopped nothing is asked")
  ok(w.api.seen.Newcomer, "but the name is recorded as seen")
  w.ndb.updatebyhonors()
  eq(w.svo.oneconcat(w.ndb.honorslist), "Newcomer", "so HONORS covers it")
end

-- 12c. Names that reach the database another way (ndb.addname, lists, import)
-- raise "NameDB got new data" without going through ndb.lookup. They are
-- looked up then, or left to HONORS when lookups are off or stopped; the names
-- already in the database at load are not.
do
  local w = world()
  w.svo.conf.usehonors, w.svo.conf.autocheck = true, false
  for _, n in ipairs({"Oldone", "Newone"}) do
    w.people[n] = {name = n, city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
  end
  w.ndb.known = {Oldone = true}
  w.ndb.updatebyhonors()
  eq(w.pending(), "Newone", "a name that arrived without a lookup is looked up, an old one isn't")
  eq(w.svo.oneconcat(w.ndb.honorslist), "Newone", "and goes to HONORS")
  ok(w.ndb.known.Newone, "and isn't new the next time")
  w.ndb.updatebyhonors()
  eq(#w.requests, 1, "so it isn't asked about twice")

  w.people.Another = {name = "Another", city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
  w.api.stopped = true
  w.ndb.updatebyhonors()
  eq(#w.requests, 1, "with lookups stopped nothing more is asked")
  eq(w.svo.oneconcat(w.ndb.honorslist), "Another, Newone", "but the new name is left to HONORS")
end

-- 12d. ndb update unranked sends HONORS the names it reset, and only those:
-- not every other xp_rank -1 row in the database.
do
  local aliassrc = read_file("src/aliases/svo (namedb)/NameDB/(ndb_update_unranked)_Re-check_all_unranked_players.lua")
  for _, usehonors in ipairs({true, false}) do
    local w = world()
    w.svo.conf.usehonors, w.svo.conf.autocheck = usehonors, false
    w.people.Unrankeda = {name = "Unrankeda", city = "rogue", immortal = 0, xp_rank = -2, api_checked = 0}
    w.people.Unrankedb = {name = "Unrankedb", city = "rogue", immortal = 0, xp_rank = -2, api_checked = 0}
    w.people.Stranger = {name = "Stranger", city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
    w.ndb.known = {Unrankeda = true, Unrankedb = true, Stranger = true}
    w.load(aliassrc, "ndb update unranked")
    local label = usehonors and "with usehonors on" or "with usehonors off"
    eq(w.people.Unrankeda.xp_rank, -1, label .. ", ndb update unranked resets the unranked")
    eq(w.ndb.honorseveryone, nil, label .. ", it doesn't ask HONORS for everyone")
    w.svo.conf.usehonors = true
    w.ndb.updatebyhonors()
    eq(w.svo.oneconcat(w.ndb.honorslist), "Unrankeda, Unrankedb",
      label .. ", HONORS gets the names it reset and not an unrelated never-honored one")
  end
end

-- 12e. One name that always fails is dropped after its retries, without
-- stopping lookups for everyone.
do
  local w = world()
  w.ndb.lookup("Alpha")
  local fail500 = "Error transferring http://api.achaea.com/characters/Alpha.json - server replied: Internal Server Error"
  for round = 1, 3 do
    w.fail("Alpha", fail500)
    w.resume()
    eq(w.pending(), "Alpha", "round " .. round .. ": the name is asked again")
  end
  eq(w.api.errors, 3, "each failure so far counted")
  w.fail("Alpha", fail500)
  eq(w.pending(), "", "after its retries the name is dropped")
  eq(w.api.resume, nil, "with no pause")
  eq(w.api.errors, 3, "and the drop doesn't count toward stopping lookups")
  eq(w.api.stopped, nil, "which go on")
  eq(#w.requests, 4, "it was asked about four times: once and three retries")
  w.ndb.lookup("Alpha")
  eq(#w.requests, 4, "and isn't asked about again this session")
  ok(w.api.seen.Alpha, "though it still counts as seen for HONORS")
  w.ndb.lookup("Bravo")
  eq(w.pending(), "Bravo", "other names are still looked up")
  w.ndb.lookup("Alpha", true)
  eq(w.requested("Alpha.json"), 5, "unless forced")
end

-- 12f. Logging in again gives the names dropped last session another go.
do
  local w = world()
  w.ndb.lookup("Alpha")
  local fail500 = "Error transferring http://api.achaea.com/characters/Alpha.json - server replied: Internal Server Error"
  for _ = 1, 3 do
    w.fail("Alpha", fail500)
    w.resume()
  end
  w.fail("Alpha", fail500)
  ok(w.api.gaveup.Alpha, "a name that kept failing is dropped")
  w.api.tries.Bravo = 2 -- a name partway to being dropped
  w.ndb.apievents("gmcp.Char.Name")
  eq(w.api.gaveup.Alpha, nil, "logging in forgets the dropped names")
  eq(w.api.tries.Bravo, nil, "and the failure counts of the rest")
  w.ndb.lookup("Alpha")
  eq(w.pending(), "Alpha", "so the name is asked about again")
end

-- 12g. A blanket block answers every request with a 403. The poll of who is
-- online can't be "no such character", so it fails each time, and the 403s
-- for names in between mustn't wipe that count: lookups still stop.
do
  local w = world()
  w.api.online = true
  local forbidden = "Error transferring %s - server replied: Forbidden"
  for _, n in ipairs({"Alpha", "Bravo", "Charlie", "Delta", "Echo"}) do
    w.resume()
    w.ndb.lookup(n)
    for name in w.pending():gmatch("%w+") do w.fail(name, forbidden:format(name)) end
    w.api.poll()
    w.fail("online", forbidden:format("http://api.achaea.com/characters.json"))
  end
  eq(w.api.stopped, true, "five failed polls stop lookups, whatever 403s came between them")
  eq(w.api.errors, 5, "every failed poll counted")
end

-- 12h. A 200 reply that isn't a character record isn't an answer about the
-- name: it is a failure, retried and counted.
do
  local w = world()
  w.people.Alpha = {name = "Alpha", city = "rogue", immortal = 0, xp_rank = -1, api_checked = 0}
  w.ndb.lookup("Alpha")
  w.answer("Alpha", "{}")
  eq(w.people.Alpha.api_checked, 0, "an empty reply doesn't mark the name checked")
  eq(w.api.notfound.Alpha, nil, "or record it as not found")
  eq(w.api.errors, 1, "it counts as a failure")
  w.resume()
  eq(w.pending(), "Alpha", "and the name is asked again")
  w.answer("Alpha", '{"count":0,"characters":[]}')
  eq(w.api.errors, 2, "another reply without a name counts again, not reset by being JSON")
end

-- 12i. whois on someone NameDB doesn't know says what will happen next.
do
  local aliassrc = read_file(DIR .. "ndb.aliases.lua")
  local function whois(setup)
    local w = world()
    w.load(aliassrc, "ndb.aliases")
    setup(w)
    w.ndb.showwhois("stranger")
    return w, w.echoes[#w.echoes] or ""
  end
  local w, said = whois(function() end)
  ok(said:find("looking them up", 1, true), "with the API on, whois says it's looking them up: " .. said)
  eq(w.pending(), "Stranger", "and does")
  w, said = whois(function(v) v.api.stopped = true end)
  ok(said:find("stopped", 1, true) and not said:find("looking them up", 1, true),
    "with lookups stopped it says so, and promises no lookup: " .. said)
  w, said = whois(function(v) v.svo.conf.ndbapi = false end)
  ok(said:find("ndbapi", 1, true) and not said:find("looking them up", 1, true),
    "with the API off it says so: " .. said)

  -- the soldier mark beside the city
  local function soldier(city_soldier, army_rank)
    local v = world()
    v.load(aliassrc, "ndb.aliases")
    v.people.Soldier = {name = "Soldier", gender = "female", immortal = 0, guild = "", city = "Eleusis", city_rank = 3,
      city_soldier = city_soldier, army_rank = army_rank, order = "", mark = "", class = "", infamous = -1,
      level = 50, xp_rank = -1, might = -1, combat_rank = -1, combat_rating = -1, dragon = 0, race = "",
      birth_day = 0, birth_hidden = -1, importance = 0, cityenemy = 0, houseenemy = 0, orderenemy = 0, iff = 2, notes = ""}
    v.ndb.showwhois("Soldier")
    for _, line in ipairs(v.cechoes) do
      local mark = line:match("City:%s+Eleusis %(cr3%)(.-)\n")
      if mark then return mark end
    end
  end
  eq(soldier(-1, -1), "", "someone never honored has no soldier mark")
  eq(soldier(-2, 4), " (S, ar4)", "a soldier with an army rank shows it")
  eq(soldier(-2, -1), " (S)", "a soldier without one shows (S)")
end

-- 12j. Turning vconfig ndbapi back on undoes a stop.
do
  local configsrc = read_file(DIR .. "ndb.configs.lua")
  local w = world()
  w.db.fetch_sql = function() return nil end
  w.load(configsrc, "ndb.configs")
  w.ndb.configs()
  w.api.online = true
  w.api.stopped, w.api.errors = true, 5
  w.svo.options.ndbapi.onenabled()
  eq(w.api.stopped, nil, "turning ndbapi on lets lookups start again")
  eq(w.api.errors, 0, "with the error count cleared")
  eq(w.requested("characters.json"), 1, "and fetches who is online, as it says it will")
end

-- 12k. HONORS for everyone ends with the run: cancelling it, or finishing.
do
  local w = world()
  w.ndb.honorseveryone, w.ndb.honorslist = true, {Alpha = true}
  w.ndb.cancelhonors(true)
  eq(w.ndb.honorseveryone, nil, "ndb.cancelhonors clears honorseveryone")

  w.ndb.honorseveryone, w.ndb.honorslist = true, {}
  w.ndb.finished_honors("NameDB finished honors", "Alpha", "quiet")
  eq(w.ndb.honorseveryone, nil, "ndb.finished_honors clears it once the list is empty")
end

-- 12l. The Immortal line only counts during an HONORS NameDB started.
do
  local immortalsrc = read_file("src/triggers/svo (namedb)/Data Capture/Honors on a person/Immortal.lua")
  local w = world()
  local merged = 0
  local merge = w.db.merge_unique
  w.db.merge_unique = function(self, ...) merged = merged + 1 return merge(self, ...) end
  w.ndb.honorsname, w.ndb.honorsid = "Alpha", nil
  w.load(immortalsrc, "Immortal")
  eq(merged, 0, "with no HONORS of NameDB's running, the line marks nobody a god")
  w.ndb.honorsid = 1
  w.load(immortalsrc, "Immortal")
  eq(merged, 1, "during one it marks the person honored")
  eq(w.people.Alpha and w.people.Alpha.immortal, 1, "as a god")
end

-- 13. ndb.init turns synchronous off outside a transaction. SQLite refuses the
-- pragma inside one, db:create leaves the connection in one, and sent there
-- it did nothing: every NameDB commit flushed to disk (about 400 ms each in
-- Mudlet on Windows, measured 2026-11-13).
-- It also adds the columns a database from before this version lacks, before
-- the classes triggers that need one of them.
do
  local initsrc = read_file(DIR .. "ndb.init.lua")
  -- rows: what the first db:fetch returns; pragmafails: the pragma's execute
  -- fails the way LuaSQL's does, nil and a message
  local function run(rows, pragmafails)
    local calls, cechoes, autocommit, fetches = {}, {}, false, 0
    local conn = {}
    function conn:commit() calls[#calls + 1] = "commit" return true end
    function conn:setautocommit(on) autocommit = on calls[#calls + 1] = "autocommit " .. tostring(on) return true end
    function conn:execute(q)
      if q:lower():find("pragma synchronous", 1, true) then
        calls[#calls + 1] = "pragma, autocommit " .. tostring(autocommit)
        if pragmafails then return nil, "Safety level may not be changed inside a transaction" end
      elseif q:find("^ALTER TABLE") then
        calls[#calls + 1] = "alter " .. q:match('ADD COLUMN "([%w_]+)"')
      elseif q:find("^CREATE TRIGGER") then
        calls[#calls + 1] = "create trigger"
      end
      return 0
    end
    local dbstub = {__conn = {namedb = conn}}
    function dbstub:create() return {people = {}} end
    function dbstub:fetch()
      fetches = fetches + 1
      return fetches == 1 and rows or {}
    end
    function dbstub:eq() end
    local ndb = {}
    local env = setmetatable({db = dbstub, ndb = ndb, tempTimer = function() end,
      cecho = function(s) cechoes[#cechoes + 1] = s end, ipairs = ipairs, next = next}, {__index = _G})
    local chunk
    if setfenv then
      chunk = assert(loadstring(initsrc, "ndb.init"))
      setfenv(chunk, env)
    else
      chunk = assert(load(initsrc, "ndb.init", "t", env))
    end
    chunk()
    return calls, cechoes, ndb
  end

  local calls, cechoes = run({})
  local pragma, after
  for i, c in ipairs(calls) do
    if c:find("^pragma") then pragma = c after = calls[i + 1] end
  end
  eq(pragma, "pragma, autocommit true", "ndb.init sends the synchronous pragma outside a transaction")
  eq(after, "autocommit false", "and puts the connection back the way db:create left it")
  eq(#cechoes, 0, "and says nothing when it takes")

  calls, cechoes = run({}, true)
  ok(cechoes[1] and cechoes[1]:find("synchronous", 1, true), "a refused pragma is reported, not ignored")

  -- a row from before army_rank, api_checked and classes: every other column there
  local old = {name = "Oldtimer", order = "", race = "", dragon = 0, mark = "", combat_rank = -1, combat_rating = -1,
    city_soldier = -1, birth_day = 0, birth_month = 0, birth_year = 0, birth_hidden = -1, arms = "", divorces = 0,
    infamous = -1, motto = "", warcry = "", level = -1}
  local ndb
  calls, cechoes, ndb = run({old})
  local alters, firsttrigger, lastalter = {}, nil, 0
  for i, c in ipairs(calls) do
    local column = c:match("^alter (.+)")
    if column then alters[#alters + 1] = column lastalter = i end
    if c == "create trigger" and not firsttrigger then firsttrigger = i end
  end
  eq(table.concat(alters, ","), "army_rank,api_checked,classes", "an old database gets the three new columns")
  ok(firsttrigger and lastalter < firsttrigger, "before the classes triggers are created")
  ok(ndb.known and ndb.known.Oldtimer, "and its names count as known at load")
end

if #failures == 0 then
  print(string.format("ALL PASS (%d checks)", checks))
  os.exit(0)
else
  print(string.format("%d of %d checks FAILED:", #failures, checks))
  for _, f in ipairs(failures) do print("  " .. f) end
  os.exit(1)
end
