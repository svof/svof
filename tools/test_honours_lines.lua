--[[
NameDB's reading of HONOURS, against the output as the game prints it since
Changes post 462 (2026-12-11): the age and the birth date are two lines now.
NameDB knows a reply by its first lines, and while it looked for the old age
line, "... is 55 years old, having been born on ...", every HONOURS went
unseen and was sent again, forever.

Reads the triggers' patterns from triggers.json, matches them line by line,
and runs their real scripts on whole replies, in a stub Mudlet. Also runs
ndb.honors from ndb_main_code.lua: a reply that never comes is asked for
honors_tries times and then given up on, which hands over to the next name.

The ordinary, dragon and hidden birth date replies are captured ones with
invented names. The wrapped ones are made from them, and the one born before
the fall is made up, as no capture of it exists. The patterns are matched by
a small translation to Lua patterns, not by PCRE, and the chain by a
stand-in for Mudlet's.

  lua tools/test_honours_lines.lua
]]

local DIR = "src/triggers/svo (namedb)/Data Capture/Honors on a person/"
local MAIN = "src/scripts/svo (namedb)/NameDB/ndb_main_code.lua"

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

local function read_file(path)
  local f = assert(io.open(path, "r"))
  local data = f:read("*a")
  f:close()
  return (data:gsub("\r\n", "\n"))
end

function string.title(self) return (self:gsub("^%l", string.upper, 1)) end
function string.trim(self) return (self:gsub("^%s+", ""):gsub("%s+$", "")) end

-- a regex as the Lua patterns it stands for, one for each way through its
-- (a|b) groups
local function to_lua(regex)
  for group in regex:gmatch("%b()") do
    if group:find("|", 1, true) then
      local first, last = regex:find(group, 1, true)
      local before, after = regex:sub(1, first - 1), regex:sub(last + 1)
      local silent = group:sub(1, 3) == "(?:"
      local ways = {}
      for choice in (group:sub(silent and 4 or 2, -2) .. "|"):gmatch("(.-)|") do
        -- a choice with a group of its own keeps it
        for _, way in ipairs(to_lua(before .. (silent and choice or "(" .. choice .. ")") .. after)) do
          ways[#ways + 1] = way
        end
      end
      return ways
    end
  end
  return { (regex:gsub("%%", "%%%%"):gsub("%-", "%%-"):gsub("([+*])%?", "-"):gsub("\\(.)", "%%%1")) }
end

local function regex_match(regex, line)
  for _, pattern in ipairs(to_lua(regex)) do
    local found = { line:find(pattern) }
    if found[1] then
      local captures = { line:sub(found[1], found[2]) }
      for i = 3, #found do captures[#captures + 1] = found[i] end
      return captures
    end
  end
end

-- every trigger in triggers.json in order: Honors, its children, then No
-- Honours and Immortal. A name, then its patterns up to the next name
local source = read_file(DIR .. "triggers.json")
local triggers = {}
for name in source:gmatch('"name": "([^"]+)",.-"patterns": %[') do
  triggers[#triggers + 1] = { name = name, patterns = {} }
end
do
  local i = 0
  for block in source:gmatch('"patterns": (%b[])') do
    i = i + 1
    for pattern, kind in block:gmatch('"pattern": "(.-)",%s*"type": "(%w+)"') do
      local t = triggers[i].patterns
      t[#t + 1] = { pattern = (pattern:gsub("\\\\", "\\")), kind = kind }
    end
  end
  assert(i == #triggers and i > 20, "triggers.json didn't read as expected; update this test")
end
assert(triggers[1].name == "Honors", "Honors isn't the first trigger; update this test")

local function matches_for(trigger, line)
  for _, p in ipairs(trigger.patterns) do
    if p.kind == "regex" then
      local m = regex_match(p.pattern, line)
      if m then return m end
    elseif p.kind == "exactMatch" and p.pattern == line then
      return { line }
    elseif p.kind == "lua" and p.pattern == "return true" then
      return { line }
    end
  end
end

local function run(code, name, env)
  local chunk
  if setfenv then
    chunk = assert(loadstring(code, name))
    setfenv(chunk, env)
  else
    chunk = assert(load(code, name, "t", env))
  end
  return chunk()
end

local function run_script(trigger_name, env)
  run(read_file(DIR .. trigger_name:gsub(" ", "_") .. ".lua"), trigger_name, env)
end

local mainsrc = read_file(MAIN)
local from = assert(mainsrc:find("local honors_tries", 1, true), "honors_tries moved; update this test's anchor")
local _, to = mainsrc:find("\nend\n", mainsrc:find("function ndb.honors(", from, true), true)
local honorsblock = mainsrc:sub(from, to)
local validsrc = read_file("src/scripts/svo (namedb)/NameDB/ndb.valid.lua")

local tries = tonumber(honorsblock:match("^local honors_tries = (%d+)"))

local function contains(t, what)
  for _, v in pairs(t) do if v == what then return true end end
  return false
end

local function world()
  local w = { sent = {}, events = {}, echoes = {}, timers = {}, enabled = false, saved = {} }
  local screen, cursor = {}, 0
  local ndb = { db = { people = {} } }
  local env = setmetatable({
    ndb = ndb, matches = {}, line = "",
    table = setmetatable({ contains = contains }, { __index = table }),
    svo = {
      conf = { ndbapi = true },
      assert = assert,
      echof = function(s, ...) w.echoes[#w.echoes + 1] = s:format(...) end,
    },
    db = { merge_unique = function(_, _, rows) w.saved[#w.saved + 1] = rows[1] end },
    send = function(command) w.sent[#w.sent + 1] = command end,
    getNetworkLatency = function() return 0 end,
    enableTrigger = function() w.enabled = true end,
    disableTrigger = function() w.enabled = false end,
    setTriggerStayOpen = function() end,
    tempTimer = function(_, fn) w.timers[#w.timers + 1] = fn return #w.timers end,
    killTimer = function(id) w.timers[id] = false end,
    raiseEvent = function(...) w.events[#w.events + 1] = { ... } end,
    tempExactMatchTrigger = function() return 1 end,
    killTrigger = function() end,
    -- blanks the line rather than taking it out, as how Mudlet renumbers the
    -- buffer during a trigger isn't modelled
    deleteLine = function() screen[cursor] = "" end,
    moveCursorEnd = function() cursor = #screen end,
    getLineNumber = function() return cursor end,
    moveCursor = function(_, y) cursor = y end,
    getCurrentLine = function() return screen[cursor] or "" end,
  }, { __index = _G })
  run(validsrc, "ndb.valid", env)
  ndb.getrankincity = function() return 3 end
  run(honorsblock, "ndb.honors", env)
  w.ndb = ndb

  -- a line from the game, then the prompt after the last one
  function w.reply(text)
    local open = false
    for line in (text .. "\n"):gmatch("(.-)\n") do
      screen[#screen + 1] = line
      cursor = #screen
      env.line = line
      local head = w.enabled and matches_for(triggers[1], line)
      if head then
        open = true
        env.matches = head
        run_script("Honors", env)
      end
      if open then
        for i = 2, #triggers do
          local t = triggers[i]
          if t.name == "No Honours" then break end
          -- Infamous needs both its patterns to match, which this doesn't do
          local m = t.name ~= "Infamous" and matches_for(t, line)
          if m then
            env.matches = m
            run_script(t.name, env)
          end
        end
      end
    end
    if open then run_script("Stop getting (honors)", env) end
    return w.saved[#w.saved]
  end

  -- the reply timer that's still running, if any, goes off
  function w.timeout()
    local id = #w.timers
    local fn = w.timers[id]
    if not fn then return false end
    w.timers[id] = false
    fn()
    return true
  end
  return w
end

local BASIC = [[
Danar Example, the Prophete of Reason (male Tash'la).
--------------------------------------------------------
He is 55 years old.
He was born on the 5th of Phaestian, 965 years after the fall of the Seleucarian Empire.
He is ranked 199th in Achaea.
He is an extremely credible character.
He is not known for acts of infamy.
He is an Obscura in Hashan.
He is a Shadowed Conscript(1) in the army of Hashan.
He is a member of the Depthswalker class.
He is sworn to Earth, with the rank of Outsider.
He is considered to be approximately 80% of your might.
He is a Guardian of Moghedu.
He is a mentor and able to take on proteges.
His warcry: 'I would rather cast a shadow than curse the light.'
He bears the arms: Sable, six seven-pointed stars.
See HONOURS DEEDS DANAR to view his 18 special honours.]]

local FIELDS = {
  name = "Danar", gender = "male", race = "tash'la", birth_day = 5, birth_year = 965,
  birth_hidden = 0, xp_rank = 199, infamous = 0, city = "Hashan", city_rank = 3, city_soldier = -2, army_rank = 1,
  class = "depthswalker", might = 80, warcry = "I would rather cast a shadow than curse the light.",
  arms = "Sable, six seven-pointed stars",
}

do -- the whole reply, and the same with the birth line wrapped by the game
  for label, text in pairs({
    ["one line"] = BASIC,
    ["wrapped"] = (BASIC:gsub("Seleucarian Empire", "Seleucarian\nEmpire")),
    ["wrapped early"] = (BASIC:gsub("years after the", "years after\nthe")),
  }) do
    local w = world()
    w.ndb.honors("danar", "manual")
    local person = w.reply(text)
    eq(person ~= nil, true, label .. ": the reply is seen")
    for field, value in pairs(FIELDS) do
      eq(person and person[field], value, label .. ": " .. field)
    end
    eq(person and person.birth_month, w.ndb.valid.months.Phaestian, label .. ": birth_month")
    eq(w.timeout(), false, label .. ": nothing is left waiting to ask again")
    eq(#w.sent, 1, label .. ": HONOURS is sent once")
    eq(w.events[1] and w.events[1][2], "Danar", label .. ": it finishes with the name")
  end
end

do -- a dragon: the class line says Dragon, which isn't a class NameDB keeps
  local w = world()
  w.ndb.honors("quinna", "manual")
  local person = w.reply([[
Tendril Quinna Example, of the Lavender (female Golden Dragon).
----------------------------------------------------------------------------
She is 454 years old.
She was born on the 14th of Mayan, 566 years after the fall of the Seleucarian Empire.
She is ranked 253rd in Achaea.
She is a member of the Dragon class.
She is sworn to Air, with the rank of Prime Minister.]])
  eq(person and person.dragon, 1, "a dragon is marked one")
  eq(person and person.class, nil, "and its class is left as it was")
  eq(person and person.birth_year, 566, "with its birth year")
end

do -- a hidden birth date has no age line
  local w = world()
  w.ndb.honors("alexa", "manual")
  local person = w.reply([[
Dreamy Alexa Example, Ribald Reeducator (female Siren).
--------------------------------------------------------------------
Her date of birth is hidden by the sand of Aeon.
She is ranked 71st in Achaea.
She is a member of the Psion class.]])
  eq(person and person.birth_hidden, 1, "a hidden birth date is read")
  eq(person and person.xp_rank, 71, "and the lines after it")
  eq(#w.sent, 1, "and it's sent once")
end

do -- born before the fall, with an age line above it: read once, saved once
  local w = world()
  w.ndb.honors("alexa", "manual")
  local person = w.reply([[
Alexa Example (female Siren).
-----------------------------
She is 1100 years old.
She was born before the fall of the Seleucarian Empire.
She is ranked 71st in Achaea.]])
  eq(person and person.xp_rank, 71, "someone born before the fall is read")
  eq(#w.saved, 1, "and saved once")
end

do -- quiet, as the queue asks: hidden as it's read, and read the same
  for label, text in pairs({
    ["ordinary"] = BASIC,
    ["born before the fall"] = "Alexa Example (female Siren).\n-----------------------------\n"
      .. "She is 1100 years old.\nShe was born before the fall of the Seleucarian Empire.\nShe is ranked 71st in Achaea.",
  }) do
    local w = world()
    local name = text:find("^Danar") and "danar" or "alexa"
    w.ndb.honors(name, "quiet")
    local person = w.reply(text)
    eq(person and person.xp_rank, name == "danar" and 199 or 71, label .. ", quiet: it's read")
    eq(#w.saved, 1, label .. ", quiet: and saved once")
    eq(w.events[1] and w.events[1][3], "quiet", label .. ", quiet: and finishes quietly")
  end
end

-- a title of their own under the name, and the line that says they're an enemy. From a
-- captured reply with invented names, but its arms are cut to one line: the real
-- ones wrapped onto a second, which the Arms trigger doesn't read
local TITLED = [[
Lord Example, Danar Sample, the Shadowmancer (male Xoran).
                 ~ Bane of the Magister ~
-----------------------------------------------------------
His date of birth is hidden by the sand of Aeon.
He is ranked 106th in Achaea.
He is the 21st ranked combatant with a rating of 212.
He is an extremely credible character.
He is not known for acts of infamy.
He is an enemy of your city.
He is a member of the Quisalis Mark.
He is an Arcanum in Hashan.
He is the Shadow Centurion(6) in the army of Hashan.
He is a member of the Blademaster class.
He is sworn to Earth, with the rank of Cacharann.
He is considered to be approximately 120% of your might.
He is a Guardian of Moghedu.
He is a mentor and able to take on proteges.
His motto: 'An example, to fill the line.'
He bears the arms: Sable, six seven-pointed stars.
-----------------------------------------------------------
See HONOURS DEEDS DANAR to view his 16 special honours.]]

do
  local fields = {
    name = "Danar", gender = "male", race = "xoran", birth_hidden = 1, xp_rank = 106, combat_rank = 21,
    combat_rating = 212, infamous = 0, cityenemy = 1, mark = "Quisalis", city = "Hashan", city_soldier = -2,
    army_rank = 6, class = "blademaster", might = 120, motto = "An example, to fill the line.",
    arms = "Sable, six seven-pointed stars",
  }
  for label, text in pairs({
    ["titled"] = TITLED,
    -- the title line isn't the name line, whatever it says
    ["titled with the name"] = (TITLED:gsub("Bane of the Magister", "Danar the Bane")),
  }) do
    for _, type in ipairs({ "manual", "quiet" }) do
      local w = world()
      w.ndb.honors("danar", type)
      local person = w.reply(text)
      for field, value in pairs(fields) do
        eq(person and person[field], value, label .. ", " .. type .. ": " .. field)
      end
      eq(person and person.houseenemy, nil, label .. ", " .. type .. ": the house flag is left alone")
      eq(person and person.orderenemy, nil, label .. ", " .. type .. ": the order flag is left alone")
      eq(#w.saved, 1, label .. ", " .. type .. ": saved once")
      eq(#w.sent, 1, label .. ", " .. type .. ": sent once")
    end
  end
end

do -- the line names each of the three they're an enemy of: "city, House, and Order" and
  -- "city and Order" are captured, the rest follow their wording
  for wording, flags in pairs({
    ["city, House, and Order"] = { city = 1, house = 1, order = 1 },
    ["city and Order"] = { city = 1, order = 1 },
    ["city and House"] = { city = 1, house = 1 },
    ["House and Order"] = { house = 1, order = 1 },
    ["House"] = { house = 1 },
    ["Order"] = { order = 1 },
  }) do
    local w = world()
    w.ndb.honors("danar", "manual")
    local person = w.reply((TITLED:gsub("enemy of your city", "enemy of your " .. wording)))
    for _, kind in ipairs({ "city", "house", "order" }) do
      eq(person and person[kind .. "enemy"], flags[kind], "an enemy of your " .. wording .. ": " .. kind .. "enemy")
    end
  end
end

-- a captured reply with invented names, with a title as wide as the page and the
-- deeds section. The last deed is made up, to be lines the triggers would take
local DEEDS = [[
Sohtanate Danar Example (male Fayad).
~ The High Sohtanate of the Inner Planes ~
------------------------------------------
He is 651 years old.
He was born on the 12th of Mayan, 370 years after the fall of the 
Seleucarian Empire.
He is ranked 28th in Achaea.
He is the 4th ranked combatant with a rating of 297.
He is an extremely credible character.
He is not known for acts of infamy.
He is an enemy of your city and Order.
He is the Silent Executioner in the Quisalis Mark.
He is a Patrician in Ashtan.
He is of the Eldritch Elite(5) in the army of Ashtan.
He is the High Sohtanate of the Inner Planes.
He is a member of the Alchemist class.
He is sworn to Earth, with the rank of Cacharann.
He is considered to be approximately 155% of your might.
He is a mentor and able to take on proteges.
His warcry: 'An example, to fill the line.'

------------ DEEDS OF RENOWN -------------

He was the first mortal to possess the Gauntlet of the Roaring Wave.

He shook the foundations of the Underworld by slaying Lord Ugrach, King of 
the Undead.

He is a Duke in Cyrene.
He is not known for acts of infamy.
He is ranked 3rd in Achaea.
He is an enemy of your House.

See HONOURS DEEDS DANAR to view his 19 special honours.]]

for _, type in ipairs({ "manual", "quiet" }) do -- the deeds don't change what was read above them
  local w = world()
  w.ndb.honors("danar", type)
  local person = w.reply(DEEDS)
  for field, value in pairs({
    name = "Danar", race = "fayad", birth_day = 12, birth_year = 370, xp_rank = 28, combat_rank = 4,
    combat_rating = 297, infamous = 0, cityenemy = 1, orderenemy = 1, mark = "Quisalis", city = "Ashtan",
    city_soldier = -2, army_rank = 5, class = "alchemist", might = 155, warcry = "An example, to fill the line.",
  }) do
    eq(person and person[field], value, "deeds, " .. type .. ": " .. field)
  end
  eq(person and person.houseenemy, nil, "deeds, " .. type .. ": an enemy line among the deeds isn't read")
  eq(#w.saved, 1, "deeds, " .. type .. ": saved once")
  eq(#w.sent, 1, "deeds, " .. type .. ": sent once")
  eq(w.events[1] and w.events[1][3], type, "deeds, " .. type .. ": and it finishes")
  eq(w.ndb.honorsread, nil, "deeds, " .. type .. ": with nothing left over")

  -- the next one, without deeds, is its own
  w.ndb.honors("danar", type)
  person = w.reply(BASIC)
  eq(person and person.city, "Hashan", "after deeds, " .. type .. ": the next reply is read afresh")
  eq(person and person.cityenemy, nil, "after deeds, " .. type .. ": without the last one's enemy flags")
end

do -- a dragon with a title, who's an enemy of all three
  local w = world()
  w.ndb.honors("quinna", "manual")
  local person = w.reply([[
Imperial Sommelier Quinna (male Elder Blue Dragon).
                   ~ Tinkerer ~
---------------------------------------------------
He is 391 years old.
He was born on the 22nd of Chronos, 630 years after the fall of the 
Seleucarian Empire.
He is ranked 18th in Achaea.
He is an enemy of your city, House, and Order.
He is a Duke in Cyrene.
He is a Warlord of the Reaches(5) in the army of Cyrene.
He is a member of the Dragon class.
---------------------------------------------------
See HONOURS DEEDS QUINNA to view his 63 special honours.]])
  for field, value in pairs({ dragon = 1, birth_year = 630, xp_rank = 18, cityenemy = 1, houseenemy = 1,
      orderenemy = 1, city = "Cyrene", army_rank = 5 }) do
    eq(person and person[field], value, "titled dragon: " .. field)
  end
end

do -- without the line the flags are left as they were, not cleared
  local w = world()
  w.ndb.honors("danar", "manual")
  local person = w.reply(BASIC)
  for _, kind in ipairs({ "city", "house", "order" }) do
    eq(person and person[kind .. "enemy"], nil, "no enemy line leaves " .. kind .. "enemy alone")
  end
end

for _, type in ipairs({ "manual", "quiet" }) do -- a reply NameDB doesn't know
  local w = world()
  w.ndb.honors("danar", type)
  local rounds = 0
  while rounds < 20 and w.timeout() do rounds = rounds + 1 end
  eq(#w.sent, tries, type .. ": it's sent honors_tries times, then no more")
  eq(#w.events, 1, type .. ": and finishes once")
  eq(w.events[1] and w.events[1][1], "NameDB finished honors", type .. ": with the event that moves the queue on")
  eq(w.events[1] and w.events[1][3], type, type .. ": which says how it was asked")
  eq(w.ndb.honorsid, nil, type .. ": and another name can be asked for")
  eq(w.ndb.gaghonours, nil, type .. ": with nothing left hidden")
  eq(w.enabled, false, type .. ": and the triggers off")
  w.ndb.honors("alexa", type)
  eq(#w.sent, tries + 1, type .. ": the next name starts afresh")
  w.timeout()
  eq(#w.sent, tries + 2, type .. ": with its own tries")
end

if #failures == 0 then
  print(string.format("ALL PASS (%d checks)", checks))
  os.exit(0)
end
print(string.format("%d of %d checks FAILED:", #failures, checks))
for _, f in ipairs(failures) do print("  " .. f) end
os.exit(1)
