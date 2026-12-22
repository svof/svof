--[[
Test of what svof fills in for a defence raised with a command.

Such an entry needs only physical = { balanceful_act = true, def = true,
action = "<command>" }: the dictionary's def_defaults gives it the rest, and
leaves alone anything the entry does its own way. This plants bare entries in
the dictionary's source and checks, over every state that decides it, when each
is raised: with nothing more, with a need of its own, and with each of armless,
paralysed and prone. It checks that basicdef's do the same, and, in every class,
that each defence is complete.

It runs svof's real loaders through tools/svof_world.lua.

Run: lua tools/test_def_defaults.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

-- entries as a coder would write them, put in the dictionary's own table
local PLANTED = [[
    testplain = { physical = { balanceful_act = true, def = true, action = "raise plain" } },
    testfree = { physical = { balanceless_act = true, def = true, action = "raise free" } },
    testarmless = { physical = { balanceful_act = true, def = true, armless = true, action = "raise armless" } },
    testparalysed = { physical = { balanceful_act = true, def = true, paralysed = true, action = "raise paralysed" } },
    testprone = { physical = { balanceful_act = true, def = true, prone = true, action = "raise prone" } },
    testneeds = { physical = { balanceful_act = true, def = true, action = "raise needs",
      needs = function() return svo.testneed end } },
    testown = {
      physical = {
        balanceful_act = true, def = true, action = "raise own",
        isadvisable = function() return 'own advisable' end,
        oncompleted = function() return 'own raised' end,
        onstart = function() return 'own start' end,
      },
    },
    testnotdefence = { physical = { balanceful_act = true, action = "not a defence" } },
    testherbdefence = { herb = { def = true, eatcure = {'kelp', 'aurum'} } },
]]
local function plant(name, source)
  if name ~= "dict" then return end
  local changed, n = source:gsub("\n    sstosvoa = {", function(anchor) return "\n" .. PLANTED .. anchor end, 1)
  assert(n == 1, "sstosvoa isn't in the dictionary to plant entries before")
  -- and one where the classes' own entries end
  changed, n = changed:gsub("\n  end %-%-end of defs\n", function(anchor)
    return anchor .. "  svo.dict.testclass = { physical = { balanceful_act = true, def = true, action = 'raise class' } }\n"
  end, 1)
  assert(n == 1, "the end of the classes' entries isn't in the dictionary")
  return changed
end

local w = world.new({ class = "Infernal", patch = plant })
local svo = w.svo
svo.basicdef("testbasic", "raise basic")
svo.basicdef("testbasicfree", "raise basic free", true, "gamesname", true)

local ENTRIES = {
  testplain = {}, testfree = {}, testclass = {}, testbasic = {}, testbasicfree = {}, testneeds = { needs = true },
  testarmless = { armless = true }, testparalysed = { paralysed = true }, testprone = { prone = true },
}

-- every state that decides it
do
  local flying = {}
  svo.doingaction = function(which) return flying[which] end
  svo.dict_balanceful_def.testother = { p = {} }
  -- the other mode says the opposite, and only the one in use counts
  local mode, other = "combat", "basic"
  svo.defs.mode = mode
  local function bit(n, i) return math.floor(n / 2 ^ i) % 2 == 1 end
  for name, entry in pairs(ENTRIES) do
    for n = 0, 2 ^ 10 - 1 do
      local up, deffing, defup, keep, keepup = bit(n, 0), bit(n, 1), bit(n, 2), bit(n, 3), bit(n, 4)
      local busy, arms, paralysis, prone, need = bit(n, 5), bit(n, 6), bit(n, 7), bit(n, 8), bit(n, 9)
      svo.defc[name] = up or nil
      svo.sys.deffing, svo.defdefup[mode][name] = deffing, defup
      svo.conf.keepup, svo.defkeepup[mode][name] = keep, keepup
      svo.defdefup[other][name], svo.defkeepup[other][name] = not defup, not keepup
      flying.testother = busy or nil
      svo.sys.canoutr = arms
      svo.affs.paralysis, svo.affs.prone = paralysis or nil, prone or nil
      svo.testneed = need or nil
      local wanted = not up and ((deffing and defup) or (keep and keepup))
      local able = not busy and (arms or entry.armless) and (entry.paralysed or not paralysis)
        and (entry.prone or not prone) and (need or not entry.needs)
      eq(svo.dict[name].physical.isadvisable(), (wanted and able) and true or false, string.format(
        "%s is raised: up %s, defup %s of %s, keepup %s of %s, another %s, arms %s, paralysis %s, prone %s, need %s",
        name, tostring(up), tostring(deffing), tostring(defup), tostring(keep), tostring(keepup), tostring(busy),
        tostring(arms), tostring(paralysis), tostring(prone), tostring(need)))
    end
    svo.affs.paralysis, svo.affs.prone = nil, nil
  end
end

-- starting it sends its command, and completing it puts it up
local echoed
local send = w.env.send
w.env.send = function(command, echo) echoed = echo return send(command, echo) end
svo.conf.commandecho = "as set"
for name in pairs(ENTRIES) do
  local got = {}
  local real = svo.defences.got
  svo.defences.got = function(which) got[#got + 1] = which end
  w.sent, echoed = {}, nil
  svo.dict[name].physical.onstart()
  eq(echoed, svo.conf.commandecho, name .. " shows its command if you have commandecho on")
  eq(table.concat(w.sent, "; "), svo.dict[name].physical.action, name .. " sends its command")
  svo.dict[name].physical.oncompleted()
  eq(table.concat(got, " "), name, name .. " is up once raised")
  svo.defences.got = real
end

-- an entry's own are kept, and only a defence with a command gets any
local own = svo.dict.testown.physical
eq(own.isadvisable(), "own advisable", "an entry's own isadvisable is kept")
eq(own.oncompleted(), "own raised", "its own oncompleted is kept")
eq(own.onstart(), "own start", "its own onstart is kept")
eq(svo.dict.testnotdefence.physical.isadvisable, nil, "what isn't a defence gets no defence's isadvisable")
eq(svo.dict.testherbdefence.physical, nil, "a defence a herb raises gets no physical block")

-- basicdef's facts
local basic, free = svo.dict.testbasic, svo.dict.testbasicfree
eq(basic.physical.balanceful_act, true, "basicdef's takes balance")
eq(basic.physical.balanceless_act, nil, "and isn't free")
eq(basic.physical.undeffable, nil, "serverside can raise it")
eq(basic.gamename, nil, "and has svof's name")
eq(free.physical.balanceful_act, nil, "basicdef's balanceless takes none")
eq(free.physical.balanceless_act, true, "and is free")
eq(free.physical.undeffable, true, "its undeffable is kept")
eq(free.gamename, "gamesname", "and so is the game's name for it")
eq(basic.physical.sendsaction, true, "a player can change basicdef's command")
eq(svo.dict.testplain.physical.sendsaction, nil, "but not a written-out entry's")

-- what each defence that def_defaults decides for says of itself, so a slip in an
-- entry shows here. These can be raised without free arms, paralysed, and prone
local function set(names)
  local t = {}
  for name in names:gmatch("%S+") do t[name] = true end
  return t
end
local FACTS = {
  armless = set[[accursedresolve barkskin bloodiedknife blur boosting boundair boundearth boundfire boundwater breath bulk
    care circulate deathsight devour diamondskin dilation disperse dragonarmour dragonbreath dragonform
    earthblessing empathy enduranceblessing eyes fortifiedair fortifiedearth fortifiedfire fortifiedwater
    fortifyall frostblessing gaiartha hiding joints kaiboost lipread mace mainaas meditate mindseye mouths qamad
    reflection shadowveil spinning stonefist stoneskin summon tentacles thermalblessing torch traceshield trusad
    tsuura ukhia unnamablepresence viridian watch waterweird willpowerblessing]],
  paralysed = set[[barkskin boosting boundair boundearth boundfire boundwater breath circulate deathsight diamondskin dilation
    dragonarmour dragonform earthblessing enduranceblessing fortifiedair fortifiedearth fortifiedfire
    fortifiedwater fortifyall frostblessing kaiboost lifevision mace meditate metawake nightsight reflection
    shield spinning stonefist stoneskin thermalblessing viridian waterweird willpowerblessing]],
  prone = set[[arctar barkskin boosting boundair boundearth boundfire boundwater breath circulate deathsight diamondskin
    dilation dragonarmour dragonform fortifiedair fortifiedearth fortifiedfire fortifiedwater fortifyall
    kaiboost mace meditate metawake spinning stonefist stoneskin viridian waterweird]],
}
-- and these wait for all of this: a defence, or with a -, one that mustn't be up;
-- doing: is an action under way, aff: an affliction, conf: an option, bal: a balance, and
-- mana: and kai: the least of each
local NEEDS = {
  deathsight = "conf:deathsight mana:501 -doing:deathsight", breath = "-doing:breath -aff:aeon -aff:asthma",
  dragonform = "-doing:waitingfordragonform", dragonarmour = "dragonform",
  dragonbreath = "dragonform -doing:dragonbreath -doing:waitingfordragonbreath",
  metawake = "-doing:metawake -aff:lullaby", nightsight = "-doing:nightsight", lifevision = "mana:600",
  mace = "-doing:waitingformace", empathy = "summon", watch = "summon", care = "summon",
  boundair = "air", boundwater = "water", boundfire = "fire", boundearth = "earth",
  fortifiedair = "air", fortifiedwater = "water", fortifiedfire = "fire", fortifiedearth = "earth",
  fortifyall = "air earth water fire mana:600", waterweird = "water", chargeshield = "air",
  stonefist = "earth", stoneskin = "earth", diamondskin = "earth water fire", reflection = "air",
  armour = "baalzadeen", syphon = "baalzadeen", mask = "baalzadeen", circulate = "air earth",
  boosting = "regeneration", kaiboost = "kai:11 -doing:kaiboost", barkskin = "earth",
  viridian = "-doing:waitingforviridian", arctar = "bal:entities",
  disperse = "shadowcloak -dragonform", shadowveil = "shadowcloak -dragonform", hiding = "shadowcloak -dragonform",
  traceshield = "bloodiedknife", lipread = "mindseye -dragonform", devour = "mouths tentacles -dragonform bal:anathema",
}
for name in pairs(set"willpowerblessing enduranceblessing frostblessing thermalblessing earthblessing") do
  NEEDS[name] = "bal:prayer mana:750"
end
for name in pairs(set"trusad tsuura ukhia qamad mainaas gaiartha") do NEEDS[name] = "-dragonform bal:word" end
for name in pairs(set"mouths bulk eyes joints tentacles unnamablepresence") do NEEDS[name] = "-dragonform bal:anathema" end
-- these are checked by themselves
local NEEDS_APART = set"dilation blur meditate"

-- gives a defence all it waits for, then takes away one thing at a time
local function check_needs(svo, name, label)
  local doing, real = {}, svo.doingaction
  svo.doingaction = function(which) return doing[which] or false end
  local function put(need, met)
    local without, kind, what = need:match("^(%-?)(%l-):?(%w+)$")
    local stat = ({ mana = "currentmana", kai = "kai" })[kind]
    if stat then
      svo.stats[stat] = met and tonumber(what) or tonumber(what) - 1
      return
    end
    local where = ({ [""] = svo.defc, aff = svo.affs, bal = svo.bals, conf = svo.conf, doing = doing })[kind]
    where[what] = (met == (without == "")) or nil
  end
  local needs, list = svo.dict[name].physical.needs, {}
  svo.defc.blind = true -- which lipread without mind's eye waits on
  svo.sys.manause, svo.stats.wp = 500, 100
  for need in NEEDS[name]:gmatch("%S+") do
    -- Sylvans have no fire to fortify
    if not (need == "fire" and name == "fortifyall" and svo.haveskillset("weatherweaving")) then list[#list + 1] = need end
  end
  for _, need in ipairs(list) do put(need, true) end
  eq(needs() and true or false, true, label .. " has all it waits for")
  for _, need in ipairs(list) do
    put(need, false)
    eq(needs() and true or false, false, label .. " waits for " .. need)
    put(need, true)
  end
  for _, need in ipairs(list) do put(need, need:sub(1, 1) == "-") end
  svo.stats.currentmana, svo.stats.kai = svo.stats.maxmana, 0
  svo.doingaction, svo.defc.blind = real, nil
end

-- every field a defence's physical block has. A misspelt one would do nothing
local FIELDS = set[[action action_name actions age alreadygot alreadyhave alreadyon armless aspriority balance
  balanceful_act balanceless_act blockingdir def dismount dragonform failed hastring indoors isadvisable name needs
  norat notonland oncompleted onkill onstart ontimeout paralysed prone sendsaction spriority undeffable unpauselater]]

-- every class's defences are complete, and none is raised unwanted. These three
-- work their command out when they're raised
local BUILDS_COMMAND = { block = true, riding = true, selfishness = true }
for class in pairs(svo.knownskills) do
  local cw = world.new({ class = class })
  local seen = 0
  for name, entry in pairs(cw.svo.dict) do
    local block = type(entry) == "table" and entry.physical
    if type(block) == "table" and block.def then
      seen = seen + 1
      local label = class .. ": " .. name
      for _, field in ipairs({ "isadvisable", "oncompleted", "onstart" }) do
        eq(type(block[field]), "function", label .. "'s physical." .. field)
      end
      eq(not block.balanceful_act, block.balanceless_act and true or false, label .. " says whether it takes balance")
      eq((block.action or block.actions) ~= nil or BUILDS_COMMAND[name] or false, true, label .. " names its command")
      eq(block.isadvisable() and true or false, false, label .. " isn't raised unwanted")
      for field in pairs(block) do eq(FIELDS[field], true, label .. "'s field " .. tostring(field)) end
      -- a basicdef says only whether it takes balance. A Depthswalker's reflection is its
      -- own entry, not the one FACTS and NEEDS describe
      local written = not block.sendsaction and not (name == "reflection" and class == "depthswalker")
      for field, names in pairs(FACTS) do eq(block[field] or false, written and names[name] or false, label .. " is " .. field) end
      if written and NEEDS[name] and block.needs then
        check_needs(cw.svo, name, label)
      else
        eq(block.needs ~= nil, written and (NEEDS[name] or NEEDS_APART[name]) and true or false, label .. " waits for something more")
      end
    end
  end
  eq(seen >= 20, true, class .. ": the defences are read, " .. seen)
end

-- those that wait for something only they do
do
  local svo = world.new({ class = "Depthswalker" }).svo
  for _, case in ipairs({ { "dilation", nil, false }, { "dilation", 0, false }, { "dilation", 1, true },
    { "dilation", 800, true }, { "dilation", 801, false }, { "blur", nil, true }, { "blur", 820, true }, { "blur", 821, false } }) do
    svo.stats.age = case[2]
    eq(svo.dict[case[1]].physical.needs() and true or false, case[3], case[1] .. " at age " .. tostring(case[2]))
  end
  svo.stats.currentwillpower, svo.stats.maxwillpower, svo.stats.currentmana, svo.stats.maxmana = 10, 10, 10, 10
  local needs = svo.dict.meditate.physical.needs
  eq(needs(), false, "meditate with full willpower and mana")
  svo.stats.currentwillpower = 9
  eq(needs(), true, "meditate with willpower to regain")
  svo.stats.currentwillpower, svo.stats.currentmana = 10, 9
  eq(needs(), true, "meditate with mana to regain")
  svo.doingaction = function(which) return which == "meditate" end
  eq(needs(), false, "meditate while meditating")

  -- lipread needs sight: mind's eye, or not being blind either as a defence or an affliction
  svo = world.new({ class = "Serpent" }).svo
  for n = 0, 7 do
    local eye, blind, blindaff = n % 2 == 1, math.floor(n / 2) % 2 == 1, n >= 4
    svo.defc.mindseye, svo.defc.blind, svo.affs.blindaff = eye or nil, blind or nil, blindaff and {} or nil
    eq(svo.dict.lipread.physical.needs() and true or false, eye or not (blind or blindaff), string.format(
      "lipread: mind's eye %s, blind %s, blindaff %s", tostring(eye), tostring(blind), tostring(blindaff)))
  end
end

if #failures > 0 then
  for i = 1, math.min(#failures, 40) do print("FAIL: " .. failures[i]) end
  print(string.format("%d checks, %d failures", checks, #failures))
  os.exit(1)
end
print(string.format("%d checks, 0 failures", checks))
print("ALL PASS")
