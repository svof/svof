--[[
Test of what svof fills in for an affliction that a herb or a focus cures.

Such an entry needs only herb = { eatcure = {<herb>, <mineral>} }, focus = {}
or both: the dictionary's aff_defaults gives it the rest, and leaves alone
anything the entry does its own way. This plants bare entries in the
dictionary's source, and checks what each default does, that an entry's own
fields are kept, and, in every class, that each such affliction is complete and
that a herb-cured one names the mineral that goes with its herb. It also checks
the seven that leave part of a focus's default out on purpose, and what an
affliction with levels gets on top: how it's gained, lost and cured by level.

It runs svof's real loaders through tools/svof_world.lua.

Run: lua tools/test_aff_defaults.lua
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
    testkelp = { herb = { eatcure = {'kelp', 'aurum'} } },
    testginger = { herb = { eatcure = {'ginger', 'antimony'} } },
    testown = {
      herb = {
        eatcure = {'kelp', 'aurum'},
        isadvisable = function() return 'own advisable' end,
        oncompleted = function() return 'own eaten' end,
        onstart = function() return 'own start' end,
        empty = function() return 'own empty' end,
      },
      aff = { oncompleted = function() return 'own gain' end, forced = function() return 'forced' end },
      gone = { oncompleted = function() return 'own gone' end },
    },
    testfocus = { herb = { eatcure = {'lobelia', 'argentum'} }, focus = {} },
    testonlyfocus = { focus = {} },
    testdisabled = { focus = { disabled = true } },
    testotherfocus = { focus = {} },
    testownfocus = {
      focus = {
        isadvisable = function() return 'own advisable' end,
        oncompleted = function() return 'own focused' end,
        onstart = function() return 'own start' end,
        empty = function() return 'own empty' end,
      },
      gone = { oncompleted = function() return 'own gone' end },
    },
    testlevels = { count = 0, herb = { eatcure = {'kelp', 'aurum'} } },
    testsiplevels = { count = 0, sip = { oncompleted = function() end } },
    testsmokelevels = { count = 0, smoke = { oncompleted = function() end } },
    testdefence = { herb = { def = true, eatcure = {'kelp', 'aurum'} } },
]]
local function plant(name, source)
  if name ~= "dict" then return end
  local changed, n = source:gsub("\n    sstosvoa = {", function(anchor) return "\n" .. PLANTED .. anchor end, 1)
  assert(n == 1, "sstosvoa isn't in the dictionary to plant entries before")
  -- and one where the classes' own entries end
  changed, n = changed:gsub("\n  end %-%-end of defs\n", function(anchor)
    return anchor .. "  svo.dict.testclass = { herb = { eatcure = {'kelp', 'aurum'} } }\n"
  end, 1)
  assert(n == 1, "the end of the classes' own entries isn't in the dictionary")
  return changed
end

do -- what each default does
  local w = world.new({ patch = plant })
  local svo = w.svo
  local taken = 0
  local lostbal_herb = svo.lostbal_herb
  svo.lostbal_herb = function(...) taken = taken + 1 return lostbal_herb(...) end

  for _, name in ipairs({ "testkelp", "testginger" }) do
    local entry = svo.dict[name]
    eq(entry.herb.isadvisable(), false, name .. ": not worth eating for without it")
    entry.aff.oncompleted()
    eq(svo.affs[name] ~= nil, true, name .. ": gaining it tracks it")
    eq(not not entry.herb.isadvisable(), true, name .. ": worth eating for with it")

    taken = 0
    entry.gone.oncompleted()
    eq(svo.affs[name], nil, name .. ": losing it removes it")
    eq(taken, 0, name .. ": and takes no balance")

    entry.aff.oncompleted()
    entry.herb.oncompleted()
    eq(svo.affs[name], nil, name .. ": eating its herb removes it")
    eq(taken, 1, name .. ": and takes herb balance")

    -- ginger's empty-cure handler leaves the balance to the entry, and
    -- kelp's takes it itself
    taken = 0
    entry.herb.empty()
    eq(taken, 1, name .. ": eating for nothing takes herb balance once")

    w.sent = {}
    entry.herb.onstart()
    eq(table.concat(w.sent, "; "):find("eat " .. entry.herb.eatcure[1], 1, true) ~= nil, true,
      name .. ": it eats its herb, sent " .. table.concat(w.sent, "; "))
  end

  svo.dict.testkelp.aff.oncompleted()
  svo.dict.testkelp.herb.empty()
  eq(svo.affs.testkelp, nil, "testkelp: eating kelp for nothing rules it out")

  local own = svo.dict.testown
  eq(own.herb.isadvisable(), "own advisable", "an entry's own isadvisable is kept")
  eq(own.herb.oncompleted(), "own eaten", "an entry's own herb.oncompleted is kept")
  eq(own.herb.onstart(), "own start", "an entry's own onstart is kept")
  eq(own.herb.empty(), "own empty", "an entry's own empty is kept")
  eq(own.aff.oncompleted(), "own gain", "an entry's own aff.oncompleted is kept")
  eq(own.aff.forced(), "forced", "an entry's other aff functions are kept")
  eq(own.gone.oncompleted(), "own gone", "an entry's own gone.oncompleted is kept")

  eq(svo.dict.testdefence.aff, nil, "a herb that puts a defence up gets no affliction")
  eq(svo.dict.testdefence.herb.isadvisable, nil, "nor a default")
  eq(svo.dict.sstosvoa.testkelp, "testkelp", "a bare entry is mapped to GMCP's name")
  eq(svo.dict.sstosvoa.testclass, "testclass", "and so is a class's own")
  eq(type(svo.dict.testclass.herb.onstart), "function", "which gets the defaults too")
end

do -- and for one a focus cures
  local w = world.new({ patch = plant })
  local svo = w.svo
  local lost = {}
  local lostbal_focus = svo.lostbal_focus
  svo.lostbal_focus = function(cured) lost[#lost + 1] = cured or "unnamed" return lostbal_focus(cured) end
  local function unknowns() return svo.affs.unknownmental and svo.dict.unknownmental.count or 0 end

  for _, name in ipairs({ "testfocus", "testonlyfocus" }) do
    svo.valid.simpleunknownmental(2)
    w.prompt()
    eq(unknowns(), 2, name .. ": with two unknown mental afflictions held")
    local entry = svo.dict[name]
    local cures = { focus = entry.focus, herb = entry.herb }
    for balance, act in pairs(cures) do
      eq(act.isadvisable(), false, name .. ": no " .. balance .. " without it")
    end
    entry.aff.oncompleted()
    for balance, act in pairs(cures) do
      eq(act.isadvisable(), true, name .. ": a " .. balance .. " for it with it")
    end

    w.sent = {}
    svo.doaction(entry.focus)
    eq(table.concat(w.sent, "; "), "focus", name .. ": it sends focus")
    for balance, act in pairs(cures) do
      eq(act.isadvisable(), false, name .. ": no second cure by " .. balance .. " while a focus is on its way")
    end
    svo.killaction(entry.focus)
    if entry.herb then
      svo.doaction(entry.herb)
      for balance, act in pairs(cures) do
        eq(act.isadvisable(), false, name .. ": no second cure by " .. balance .. " while its herb is being eaten")
      end
      svo.killaction(entry.herb)
      svo.doaction(svo.dict.testotherfocus.focus)
      eq(entry.herb.isadvisable(), true, name .. ": its herb can go while a focus for something else does")
      svo.killaction(svo.dict.testotherfocus.focus)
    end
    eq(entry.focus.action, "focus", name .. ": and focus is the command it's known by")

    lost = {}
    entry.focus.oncompleted()
    eq(svo.affs[name], nil, name .. ": the focus removes it")
    eq(table.concat(lost, " "), name, name .. ": and takes focus balance, saying what it cured")
    eq(unknowns(), 2, name .. ": and takes off no unknown mental")

    entry.aff.oncompleted()
    lost = {}
    entry.gone.oncompleted()
    eq(svo.affs[name], nil, name .. ": losing it removes it")
    eq(unknowns(), 2, name .. ": and takes off no unknown mental, as svof knew it")
    eq(#lost, 0, name .. ": and no balance")

    entry.aff.oncompleted()
    svo.dict.testotherfocus.aff.oncompleted()
    lost = {}
    entry.focus.empty()
    eq(table.concat(lost, " "), "unnamed", name .. ": focusing for nothing takes focus balance once")
    eq(svo.affs[name], nil, name .. ": and rules it out")
    eq(svo.affs.testotherfocus, nil, name .. ": and whatever else a focus cures")
  end

  svo.dict.testdisabled.aff.oncompleted()
  eq(svo.dict.testdisabled.focus.isadvisable(), false, "a focus marked disabled is never worth it")
  eq(svo.dict.fear.focus.disabled, true, "fear's focus is marked disabled")
  svo.addaffdict(svo.dict.fear)
  eq(svo.dict.fear.focus.isadvisable(), false, "so svof never focuses for fear")

  -- these leave part of the default out, so shortening them further would
  -- change what they do: they don't say what the focus cured, which whispering
  -- madness makes svof wait longer for
  for _, name in ipairs({ "peace", "inlove", "stuttering" }) do
    svo.addaffdict(svo.dict[name])
    lost = {}
    svo.dict[name].focus.oncompleted()
    eq(table.concat(lost, " "), "unnamed", name .. ": a focus for it doesn't say what it cured")
  end

  local own = svo.dict.testownfocus
  eq(own.focus.isadvisable(), "own advisable", "an entry's own focus.isadvisable is kept")
  eq(own.focus.oncompleted(), "own focused", "an entry's own focus.oncompleted is kept")
  eq(own.focus.onstart(), "own start", "an entry's own focus.onstart is kept")
  eq(own.focus.empty(), "own empty", "an entry's own focus.empty is kept")
  eq(own.focus.action, nil, "and one that sends its own command isn't known by focus")
  eq(own.gone.oncompleted(), "own gone", "an entry's own gone.oncompleted is kept with a focus")
end

local classes = {}
for class in pairs(world.new({ class = "Infernal" }).svo.knownskills) do classes[#classes + 1] = class end
table.sort(classes)
eq(#classes > 20, true, "every class is read")

do -- and for one with levels
  local w = world.new({ patch = plant })
  local svo = w.svo
  local taken, told = 0, {}
  local lostbal_herb, updateaffcount = svo.lostbal_herb, svo.updateaffcount
  svo.lostbal_herb = function(...) taken = taken + 1 return lostbal_herb(...) end
  svo.updateaffcount = function(which) told[#told + 1] = which.name .. which.count return updateaffcount(which) end

  for _, name in ipairs({ "testlevels", "testsiplevels", "testsmokelevels" }) do
    local entry = svo.dict[name]
    entry.aff.oncompleted()
    eq(svo.affs[name] ~= nil, true, name .. ": gaining it tracks it")
    eq(entry.count, 1, name .. ": and having it at all is level 1")
    eq(svo.affl[name].count, 1, name .. ": which scripts see")
    entry.aff.oncompleted("3")
    eq(entry.count, 3, name .. ": DIAGNOSE gives a higher level")
    entry.aff.oncompleted("2")
    entry.aff.oncompleted()
    eq(entry.count, 3, name .. ": and a lower one, or none, leaves it")

    told = {}
    entry.gone.general_cure(1)
    eq(entry.count, 3, name .. ": a cure that leaves some leaves the level to GMCP")
    eq(table.concat(told, " "), name .. 3, name .. ": and tells scripts the level")
    for _, way in ipairs({ "oncompleted", "general_cured" }) do
      entry.aff.oncompleted(2)
      entry.gone[way]()
      eq(svo.affs[name], nil, name .. ": gone." .. way .. " removes it")
      eq(entry.count, 0, name .. ": and gone." .. way .. " starts its level over")
    end
  end
  eq(taken, 0, "none of which takes herb balance")

  local entry = svo.dict.testlevels
  entry.aff.oncompleted(2)
  told = {}
  entry.herb.oncompleted()
  eq(svo.affs.testlevels ~= nil, true, "testlevels: a herb that leaves some keeps it")
  eq(entry.count, 2, "testlevels: and leaves the level to GMCP")
  eq(table.concat(told, " "), "testlevels2", "testlevels: and tells scripts the level")
  eq(taken, 1, "testlevels: and takes herb balance")
  entry.herb.cured()
  eq(svo.affs.testlevels, nil, "testlevels: a herb that leaves none removes it")
  eq(entry.count, 0, "testlevels: and starts its level over")
  eq(taken, 2, "testlevels: and takes herb balance")

  for _, name in ipairs({ "testsiplevels", "testsmokelevels" }) do
    eq(svo.dict[name].herb, nil, name .. ": isn't given a herb")
  end
  -- GMCP's Remove comes before the cure's line, so it can be gone already
  for way, act in pairs({ herb = entry.herb.oncompleted, gone = entry.gone.general_cure }) do
    eq((pcall(act)), true, "testlevels: " .. way .. " that leaves some raises nothing once it's gone")
    eq(svo.affs.testlevels, nil, "testlevels: " .. way .. " doesn't bring it back")
  end

  w.env.gmcp.Char.Afflictions = { List = {} }
  svo.signals.gmcpcharafflictionslist:emit()
  entry = svo.dict.pyre
  eq((pcall(entry.aff.oncompleted, 2)), true, "pyre: a gain GMCP refuses raises nothing")
  eq(svo.affs.pyre, nil, "pyre: which isn't tracked")
  eq(entry.count, 0, "pyre: and has no level")

  w.env.gmcp.Char.Afflictions = { List = { { name = "pyre (3)" } } }
  svo.signals.gmcpcharafflictionslist:emit()
  for way, act in pairs({ cured = entry.herb.cured, oncompleted = entry.gone.oncompleted, general_cured = entry.gone.general_cured }) do
    act()
    eq(svo.affs.pyre ~= nil, true, "pyre: " .. way .. " keeps it while GMCP reports it")
    eq(entry.count, 3, "pyre: and " .. way .. " keeps its level")
  end
end

-- the counted ones that aren't levels, and the burns, which keep their own
local NO_LEVELS = {
  ablaze = true, bleeding = true, paradox = true, unknownany = true, unknownmental = true, unknowncure = true,
  unknowncrippledlimb = true, unknowncrippledarm = true, unknowncrippledleg = true,
}
-- one herb cures every level of these, so their entries say so themselves
local CURES_ALL_LEVELS = { unweavingbody = true, unweavingmind = true, crescendo = true }
for _, class in ipairs(classes) do
  local svo = world.new({ class = class }).svo
  local seen, focuses, levels = 0, 0, 0
  for name, entry in pairs(svo.dict) do
    if type(entry) == "table" and entry.aff and entry.count then
      local label = class .. ": " .. name
      if NO_LEVELS[name] then
        eq(entry.gone.general_cured, nil, label .. " isn't given levels")
      else
        levels = levels + 1
        for _, field in ipairs({ "oncompleted", "general_cure", "general_cured" }) do
          eq(type(entry.gone and entry.gone[field]), "function", label .. "'s gone." .. field)
        end
        if entry.herb then
          eq(type(entry.herb.cured), "function", label .. "'s herb.cured")
          svo.addaffdict(entry)
          entry.herb.oncompleted()
          eq(svo.affs[name] == nil, CURES_ALL_LEVELS[name] or false, label .. "'s herb cures every level")
          svo.rmaff(name)
        end
      end
    end
    local focus = type(entry) == "table" and entry.focus
    if focus then
      focuses = focuses + 1
      local label = class .. ": " .. name
      for _, field in ipairs({ "isadvisable", "oncompleted", "onstart", "empty" }) do
        eq(type(focus[field]), "function", label .. "'s focus." .. field)
      end
      eq(type(entry.aff and entry.aff.oncompleted), "function", label .. "'s aff.oncompleted")
      eq(type(entry.gone and entry.gone.oncompleted), "function", label .. "'s gone.oncompleted")
    end
    local herb = type(entry) == "table" and entry.herb
    if herb and not herb.def then
      seen = seen + 1
      local label = class .. ": " .. name
      for _, field in ipairs({ "isadvisable", "oncompleted", "onstart", "empty" }) do
        eq(type(herb[field]), "function", label .. "'s herb." .. field)
      end
      eq(type(entry.aff and entry.aff.oncompleted), "function", label .. "'s aff.oncompleted")
      eq(type(entry.gone and entry.gone.oncompleted), "function", label .. "'s gone.oncompleted")
      local cure = type(herb.eatcure) == "table" and herb.eatcure or {}
      local item = cure[1] or "nothing"
      eq(type(svo.empty["eat_" .. item]), "function", label .. "'s herb, " .. item .. ", has an empty-cure handler")
      eq(svo.rift.herb_conversions[item], cure[2] or "no mineral", label .. "'s mineral goes with its herb")
    end
  end
  eq(seen >= 50, true, class .. ": the herb-cured afflictions are read, " .. seen)
  eq(focuses >= 20, true, class .. ": the focus-cured afflictions are read, " .. focuses)
  eq(levels, 15, class .. ": the afflictions with levels are read")
end

-- pyre's own rule: no bellwort for it while rage can cure it, for a class with
-- rage. Without its isadvisable the defaults would eat whenever you have pyre
for class, rages in pairs({ Infernal = true, Occultist = false }) do
  local svo = world.new({ class = class }).svo
  svo.addaffdict(svo.dict.pyre)
  local ready
  svo.dict.rage = svo.dict.rage or { misc = {} }
  svo.dict.rage.misc.isadvisable = function() return ready end
  ready = true
  eq(svo.dict.pyre.herb.isadvisable() and true, not rages, class .. ": pyre's herb while rage can cure it")
  ready = false
  eq(svo.dict.pyre.herb.isadvisable() and true, true, class .. ": pyre's herb while rage can't")
end

if #failures > 0 then
  for _, f in ipairs(failures) do print("FAIL: " .. f) end
  print(string.format("%d checks, %d failures", checks, #failures))
  os.exit(1)
end
print(string.format("%d checks, 0 failures", checks))
print("ALL PASS")
