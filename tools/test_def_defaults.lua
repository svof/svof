--[[
Test of what svof fills in for a defence raised with a command.

Such an entry needs only physical = { balanceful_act = true, def = true,
action = "<command>" }: the dictionary's def_defaults gives it the rest, and
leaves alone anything the entry does its own way. This plants bare entries in
the dictionary's source and checks, over every state that decides it, when each
is raised: with nothing more, with a need of its own, and with each of armless,
paralysed and prone. It checks that basicdef's do the same, and, in every class,
that each defence is complete, and what each entry says of itself: the states it
can be raised in, what it waits for, its command and its name in the game. The
groups the dictionary writes together are checked too: that taking up a stance or a
form ends the others, and when and how svof changes morph for a defence.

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
    testactions = { physical = { balanceful_act = true, def = true, actions = {"raise first", "raise second"} } },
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
  testplain = {}, testactions = {}, testfree = {}, testclass = {}, testbasic = {}, testbasicfree = {}, testneeds = { needs = true },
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
  local block = svo.dict[name].physical
  eq(table.concat(w.sent, "; "), block.action or block.actions[1], name .. " sends its command")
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

-- the stances and forms: each ends the others, and raises only in its own path
for _, group in ipairs({
  { class = "Blademaster", doya = "doya", thyr = "thyr", mir = "mir", arash = "arash", sanya = "sanya" },
  { class = "Monk", path = "tekura", horse = "hrs", eagle = "egs", cat = "cts", bear = "brs", rat = "rts",
    scorpion = "scs", dragon = "drs" },
  { class = "Monk", path = "shikudo", tykonos = "adopt tykonos form", willow = "adopt willow form",
    rain = "adopt rain form", oak = "adopt oak form", gaital = "adopt gaital form",
    maelstrom = "adopt maelstrom form" },
}) do
  local cw = world.new({ class = group.class })
  local svo, class, path = cw.svo, group.class, group.path
  group.class, group.path = nil, nil
  svo.me.path = path
  svo.sys.deffing, svo.conf.keepup = false, true
  local function advisable(name) return svo.dict[name].physical.isadvisable() end
  for name, command in pairs(group) do
    svo.defkeepup[svo.defs.mode][name] = true
    eq(advisable(name), true, name .. " is taken up")
    cw.sent = {}
    svo.dict[name].physical.onstart()
    eq(table.concat(cw.sent, "; "), command, name .. "'s command")
    for other in pairs(group) do svo.defc[other] = true end
    svo.dict[name].physical.oncompleted()
    for other in pairs(group) do
      eq(svo.defc[other] and true or false, other == name, name .. " up leaves " .. other)
    end
    if class == "Blademaster" then
      for other in pairs(group) do
        svo.defkeepup[svo.defs.mode][other] = true
        eq(advisable(other), false, other .. " waits while in " .. name)
        svo.defkeepup[svo.defs.mode][other] = nil
      end
    else
      svo.defc[name] = nil
      svo.defc.riding = true
      eq(advisable(name), false, name .. " isn't taken up while riding")
      svo.defc.riding = nil
      svo.me.path = path == "tekura" and "shikudo" or "tekura"
      eq(advisable(name), false, name .. " isn't taken up on the other path")
      svo.me.path = path
    end
    svo.defc[name] = nil
    svo.defkeepup[svo.defs.mode][name] = nil
  end
end
do -- Tekura's blocks and Shikudo's grip need their own path; the blocks can be raised paralysed, grip can't
  local svo = world.new({ class = "Monk" }).svo
  svo.sys.deffing, svo.conf.keepup = false, true
  for name, path in pairs({ bodyblock = "tekura", evadeblock = "tekura", pinchblock = "tekura", grip = "shikudo" }) do
    svo.defkeepup[svo.defs.mode][name] = true
    for _, on in ipairs({ "tekura", "shikudo" }) do
      svo.me.path = on
      eq(svo.dict[name].physical.isadvisable(), on == path, name .. " on the path of " .. on)
    end
    svo.me.path, svo.affs.paralysis = path, {}
    eq(svo.dict[name].physical.isadvisable(), name ~= "grip", name .. " while paralysed")
    svo.affs.paralysis, svo.defc.riding = nil, true
    eq(svo.dict[name].physical.isadvisable(), name == "grip", name .. " while riding")
    svo.defc.riding = nil
  end
end

-- changing morph, from human, in the wrong morph, and in one that will do
for class, own in pairs({ Sentinel = { "basilisk", "jaguar" }, Druid = { "wyvern", "hydra" } }) do
  local cw = world.new({ class = class })
  local svo, sk = cw.svo, cw.svo.sk
  local waits
  local doaction = svo.doaction
  svo.doaction = function(which)
    if which == svo.dict.waitingformorph.waitingfor then waits = true else return doaction(which) end
  end
  -- what it sends in a morph (nil is human), and whether svof then waits for a morph
  local function sends(name, morph, transmorph, flame, truemorph)
    sk.clearmorphs()
    if morph then svo.defc[morph] = true end
    svo.defc.flame = flame
    svo.conf.transmorph, svo.conf.truemorph = transmorph, truemorph
    cw.sent, waits = {}, false
    svo.dict[name].physical.onstart()
    return table.concat(cw.sent, "; ") .. (waits and " (waits)" or "")
  end
  for _, morph in ipairs(own) do
    eq(type(svo.dict[morph]), "table", class .. " has " .. morph)
    eq(sk.morphsforskill.nightsight ~= nil, true, class .. " has morphs")
  end
  for _, morph in ipairs({ "squirrel", "icewyrm", own[1], own[2] }) do
    local label = class .. ": " .. morph
    eq(sends(morph), "morph " .. morph .. " (waits)", label .. " from human")
    eq(sends(morph, nil, nil, true), "relax flame; morph " .. morph .. " (waits)", label .. " with flame up")
    eq(sends(morph, "turtle"), "human (waits)", label .. " from another morph")
    eq(sends(morph, "turtle", true), "morph " .. morph .. " (waits)", label .. " with transmorph")
    eq(sends(morph, nil, nil, nil, true), "morph " .. morph, label .. " with truemorph")
    svo.defc.turtle, svo.defc.flame = true, nil
    svo.dict[morph].physical.oncompleted()
    eq(svo.defc[morph] and not svo.defc.turtle, true, label .. " replaces the morph before it")
    svo.dict[morph].gone.oncompleted()
    eq(svo.defc[morph] or false, false, label .. " can go")
  end
  for skill, command in pairs({ elusiveness = "elusiveness on", temperance = "temperance", stealth = "stealth on",
    resistance = "resistance", rest = "rest", flame = "summon flame", vitality = "vitality", fitness = "fitness" }) do
    local label, first = class .. ": " .. skill, sk.morphsforskill[skill][1]
    eq(sends(skill, first), command, label .. " in a morph that has it")
    eq(sends(skill), "morph " .. first .. " (waits)", label .. " from human")
    eq(sends(skill, "turtle"), "human", label .. " in a morph without it")
    eq(sends(skill, "turtle", true, true), "relax flame; morph " .. first .. " (waits)", label .. " with transmorph")
  end
  svo.defc.temperance = true
  svo.dict.temperance.gone.oncompleted()
  eq(svo.defc.temperance or false, false, class .. ": temperance can go")
  local night = class == "Druid" and "wyvern" or sk.morphsforskill.nightsight[1]
  for name, command in pairs({ affinity = "embrace spirit", bonding = "bond spirit" }) do
    eq(sends(name, "turtle"), command, class .. ": " .. name .. " in any morph")
    eq(sends(name), "morph " .. night .. " (waits)", class .. ": " .. name .. " from human")
  end

  -- when: not while waiting for a morph, nor when svof can't morph, and a morph waits on
  -- the defences that need their own
  sk.clearmorphs()
  svo.defc.flame = nil
  svo.sys.deffing, svo.conf.keepup = false, true
  local keepup, waiting = svo.defkeepup[svo.defs.mode], false
  local doing = svo.doingaction
  svo.doingaction = function(which) return which == "waitingformorph" and waiting or doing(which) end
  for _, name in ipairs({ "squirrel", "elusiveness", "flame", "affinity" }) do
    local block = svo.dict[name].physical
    keepup[name] = true
    eq(block.isadvisable(), true, class .. ": " .. name .. " is raised")
    waiting = true
    eq(block.isadvisable(), false, class .. ": " .. name .. " waits for a morph under way")
    waiting = false
    svo.affs.cantmorph = {}
    eq(block.isadvisable(), name == "affinity", class .. ": " .. name .. " when svof can't morph")
    svo.affs.cantmorph = nil
    keepup[name] = nil
  end
  keepup.bonding = true
  eq(svo.dict.bonding.physical.isadvisable(), false, class .. ": bonding needs a morph")
  svo.defc.turtle = true
  eq(svo.dict.bonding.physical.isadvisable(), true, class .. ": and is raised in one")
  svo.affs.cantmorph = {}
  eq(svo.dict.bonding.physical.isadvisable(), false, class .. ": but not when svof can't morph")
  svo.affs.cantmorph = nil
  svo.defc.turtle, keepup.bonding = nil, nil
  keepup.squirrel = true
  for _, skill in ipairs({ "flame", "lyre", "rest", "resistance", "stealth", "temperance", "elusiveness" }) do
    keepup[skill] = true
    eq(svo.dict.squirrel.physical.isadvisable(), false, class .. ": a morph waits for " .. skill)
    svo.defc[skill] = true
    eq(svo.dict.squirrel.physical.isadvisable(), true, class .. ": and not once it's up, " .. skill)
    svo.defc[skill], keepup[skill] = nil, nil
  end
  svo.sys.deffing = true
  eq(svo.dict.squirrel.physical.isadvisable(), false, class .. ": keepup's morph waits while deffing")
  local defup = svo.defdefup[svo.defs.mode]
  defup.squirrel = true
  eq(svo.dict.squirrel.physical.isadvisable(), true, class .. ": defup's morph is raised while deffing")
  svo.defc.squirrel = true
  eq(svo.dict.squirrel.physical.isadvisable(), false, class .. ": but not when it's up")
  svo.defc.squirrel = nil
  local balanceful = svo.codepaste.balanceful_defs_codepaste
  svo.codepaste.balanceful_defs_codepaste = function() return true end
  eq(svo.dict.squirrel.physical.isadvisable(), false, class .. ": nor while another defence is being raised")
  svo.codepaste.balanceful_defs_codepaste = balanceful
  defup.squirrel, keepup.squirrel = nil, nil
end

-- what each defence that def_defaults decides for says of itself, so a slip in an
-- entry shows here: the defences that can be raised without free arms, while
-- paralysed, or prone; those serverside doesn't raise; and those that take no balance
local function set(names)
  local t = {}
  for name in names:gmatch("%S+") do t[name] = true end
  return t
end
local FACTS = {
  armless = set[[accursedresolve arash barkskin bear bindall bloodiedknife blur bodyblock bonding boosting boundair
    boundearth boundfire boundwater breath bulk care cat circulate deathsight devour diamondskin
    dilation disperse doya dragon dragonarmour dragonbreath dragonform eagle earthblessing elusiveness
    empathy enduranceblessing evadeblock eyes flame fortifiedair fortifiedearth fortifiedfire
    fortifiedwater fortifyall frostblessing gaiartha gaital hiding horse joints kaiboost lipread mace
    maelstrom mainaas meditate mindseye mir mouths oak pinchblock qamad rain rat reflection resistance
    rest sanya scorpion shadowveil simultaneity spinning stealth stonefist stoneskin summon temperance
    tentacles thermalblessing thyr torch traceleech traceshield trusad tsuura tykonos ukhia
    unnamablepresence viridian watch waterweird willow willpowerblessing]],
  paralysed = set[[affinity arash barkskin bear bindall bodyblock bonding boosting boundair boundearth boundfire
    boundwater breath cat circulate deathsight diamondskin dilation doya dragon dragonarmour dragonform
    eagle earthblessing elusiveness enduranceblessing evadeblock flame fortifiedair fortifiedearth
    fortifiedfire fortifiedwater fortifyall frostblessing gaital horse kaiboost lifevision mace
    maelstrom meditate metawake mir nightsight oak pinchblock rain rat reflection resistance rest sanya
    scorpion shield simultaneity spinning stealth stonefist stoneskin temperance thermalblessing thyr
    tykonos viridian waterweird willow willpowerblessing]],
  prone = set[[arash arctar barkskin bear bindall bodyblock bonding boosting boundair boundearth boundfire
    boundwater breath cat circulate deathsight diamondskin dilation doya dragon dragonarmour dragonform
    eagle elusiveness evadeblock flame fortifiedair fortifiedearth fortifiedfire fortifiedwater
    fortifyall gaital horse kaiboost mace maelstrom meditate metawake mir oak pinchblock rain rat
    resistance rest sanya scorpion simultaneity spinning stealth stonefist stoneskin temperance thyr
    tykonos viridian waterweird willow]],
  undeffable = set[[adagio affinity air allegro arash arctar armour baalzadeen bear bindall block bloodiedknife bonding
    boundair boundearth boundfire boundwater care cat cheetah condor devil dilation doya dragon
    dragonform eagle earth earthblessing elephant elusiveness empathy enduranceblessing extispicy fire
    flail flame fortifiedair fortifiedearth fortifiedfire fortifiedwater fortifyall frostblessing gaital
    gopher gorilla harrying hawkstep hiding horse hyena icewyrm jackdaw lyre mace maelstrom mask
    meditate mir moderato nightingale oak owl rain rat resistance rest riding sanya scorpion shadowcloak
    simultaneity sloth spinning squirrel stealth summon syphon temperance thermalblessing thyr torch
    turtle tykonos viridian vitality vivace watch water waterweird wavedance wildcat willow
    willpowerblessing wolf wolverine]],
  balanceless_act = set[[block boosting breath deathsight dilation dragonbreath grip kaiboost meditate metawake nightsight]],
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
  traceshield = "bloodiedknife", traceleech = "bloodiedknife", bindall = "air earth water fire mana:750", lipread = "mindseye -dragonform", devour = "mouths tentacles -dragonform bal:anathema",
}
for name in pairs(set"willpowerblessing enduranceblessing frostblessing thermalblessing earthblessing") do
  NEEDS[name] = "bal:prayer mana:750"
end
for name in pairs(set"trusad tsuura ukhia qamad mainaas gaiartha") do NEEDS[name] = "-dragonform bal:word" end
for name in pairs(set"mouths bulk eyes joints tentacles unnamablepresence") do NEEDS[name] = "-dragonform bal:anathema" end
-- these are checked by themselves
local NEEDS_APART = set[[dilation blur meditate adagio allegro moderato vivace harrying hawkstep wavedance
  simultaneity doya thyr mir arash sanya horse eagle cat bear rat scorpion dragon tykonos willow rain oak gaital
  maelstrom bodyblock evadeblock pinchblock grip elusiveness temperance stealth resistance rest flame affinity bonding]]
-- what the ones the dictionary writes together send, and the game's name for them.
-- The stances, forms and morphs are checked with their groups
local COMMANDS = {
  air = "channel air", water = "channel water", earth = "channel earth", fire = "channel fire",
  simultaneity = "simultaneity", bindall = "bind all",
  adagio = "tempo adagio", allegro = "tempo allegro", moderato = "tempo moderato", vivace = "tempo vivace",
  harrying = "dance harrying", hawkstep = "dance hawkstep", wavedance = "dance wavedance",
  bodyblock = "bdb", evadeblock = "evb", pinchblock = "pnb", grip = "grip",
  traceshield = "trace shield me", traceleech = "trace leech me", bloodiedknife = "crux let me",
  torch = "manifest torch", accursedresolve = "accursed resolve",
}
local NAMES = { grip = "gripping", traceshield = "shieldlogograph", traceleech = "leechlogograph" }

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
    -- Sylvans have no fire to bind or fortify
    if not (need == "fire" and (name == "fortifyall" or name == "bindall") and svo.haveskillset("weatherweaving")) then list[#list + 1] = need end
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
-- and these are another defence, with the name of one in another class
local ANOTHERS = { depthswalker = set"reflection", monk = set"vitality", druid = set"bear eagle", sentinel = set"bear eagle" }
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
      -- a basicdef says only whether it takes balance, and these have another class's name
      local written = not block.sendsaction and not (ANOTHERS[class] and ANOTHERS[class][name])
      if written then
        for field, names in pairs(FACTS) do eq(block[field] or false, names[name] or false, label .. " is " .. field) end
      end
      if COMMANDS[name] then
        cw.sent = {}
        block.onstart()
        eq(table.concat(cw.sent, "; "), COMMANDS[name], label .. "'s command")
        eq(entry.gamename, NAMES[name], label .. "'s name in the game")
      end
      if written and NEEDS[name] and block.needs then
        check_needs(cw.svo, name, label)
      else
        eq(block.needs ~= nil, written and (NEEDS[name] or NEEDS_APART[name]) and true or false, label .. " waits for something more")
      end
    end
  end
  eq(seen >= 20, true, class .. ": the defences are read, " .. seen)
end

-- flame's other commands, for when you raise it yourself
eq(table.concat(world.new({ class = "Druid" }).svo.dict.flame.physical.actions, "; "), "summon flame; summon fire; ignite",
  "flame's commands")

-- the torch puts out a fire on you
do
  local w
  for class in pairs(svo.knownskills) do
    w = world.new({ class = class })
    if w.svo.dict.torch then break end
  end
  w.svo.addaffdict(w.svo.dict.ablaze)
  w.svo.dict.torch.physical.oncompleted()
  eq(w.svo.defc.torch and not w.svo.affs.ablaze, true, "the torch is up, and you're no longer ablaze")
end

-- each channel opens for itself alone, and closes alone
for class, channels in pairs({ Magi = { "air", "earth", "fire", "water" }, Sylvan = { "air", "earth", "water" } }) do
  local svo = world.new({ class = class }).svo
  svo.sys.deffing, svo.conf.keepup = false, true
  local keepup = svo.defkeepup[svo.defs.mode]
  eq(svo.dict.fire ~= nil, class == "Magi", class .. ": the fire channel")
  for _, wanted in ipairs(channels) do
    svo.stats.currentmana = 2000
    for _, channel in ipairs(channels) do svo.defc[channel], keepup[channel] = nil, nil end
    keepup[wanted] = true
    for _, channel in ipairs(channels) do
      eq(svo.dict[channel].physical.isadvisable(), channel == wanted, class .. ": " .. channel .. " with " .. wanted .. " on keepup")
    end
    for _, channel in ipairs(channels) do svo.defc[channel] = true end
    svo.dict[wanted].gone.oncompleted()
    for _, channel in ipairs(channels) do
      eq(svo.defc[channel] and true or false, channel ~= wanted, class .. ": " .. channel .. " once " .. wanted .. " is gone")
    end
    svo.dict[wanted].physical.oncompleted()
    eq(svo.defc[wanted], true, class .. ": " .. wanted .. " is open once channeled")
  end
  -- simultaneity opens them all, when none is open and there's the mana
  for _, channel in ipairs(channels) do svo.defc[channel], keepup[channel] = nil, nil end
  keepup.simultaneity, svo.defc.simultaneity = true, nil
  eq(svo.dict.simultaneity.physical.isadvisable(), true, class .. ": simultaneity with none open")
  svo.stats.currentmana = 999
  eq(svo.dict.simultaneity.physical.isadvisable(), false, class .. ": and too little mana")
  svo.stats.currentmana, svo.defc.air = 1000, true
  eq(svo.dict.simultaneity.physical.isadvisable(), false, class .. ": and with one open")
  -- simultaneity on keepup: one open, the others open one by one; none open, they
  -- wait for simultaneity, unless it's ignored
  for _, channel in ipairs(channels) do
    eq(svo.dict[channel].physical.isadvisable(), channel ~= "air", class .. ": " .. channel .. " with air open and simultaneity on keepup")
  end
  svo.defc.air = nil
  for _, ignored in ipairs({ false, true }) do
    svo.ignore.simultaneity = ignored or nil
    eq(svo.dict.simultaneity.physical.isadvisable(), not ignored, class .. ": simultaneity" .. (ignored and " ignored" or ""))
    for _, channel in ipairs(channels) do
      eq(svo.dict[channel].physical.isadvisable(), ignored, class .. ": " .. channel .. " with none open" .. (ignored and " and simultaneity ignored" or ""))
    end
  end
  svo.ignore.simultaneity, keepup.simultaneity = nil, nil
end

-- a Bard's dances and tempos: keepup leaves alone one the player picked
do
  local svo = world.new({ class = "Bard" }).svo
  svo.sys.deffing, svo.conf.keepup = false, true
  local keepup = svo.defkeepup[svo.defs.mode]
  for _, list in ipairs({ { "adagio", "allegro", "moderato", "vivace" }, { "harrying", "hawkstep", "wavedance" } }) do
    for _, name in ipairs(list) do
      keepup[name] = true
      eq(svo.dict[name].physical.isadvisable(), true, name .. " with none up")
      for _, other in ipairs(list) do
        if other ~= name then
          svo.defc[other] = true
          eq(svo.dict[name].physical.isadvisable(), false, name .. " with " .. other .. " up")
          svo.sys.deffing, svo.defdefup[svo.defs.mode][name] = true, true
          eq(svo.dict[name].physical.isadvisable(), true, "defup's " .. name .. " with " .. other .. " up")
          svo.sys.deffing, svo.defdefup[svo.defs.mode][name] = false, nil
          svo.defc[other] = nil
        end
      end
      keepup[name] = nil
    end
  end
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
