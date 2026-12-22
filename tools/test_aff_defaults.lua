--[[
Test of what svof fills in for an affliction that a herb, a focus, a pipe or a
salve cures.

Such an entry needs only herb = { eatcure = {<herb>, <mineral>} },
smoke = { smokecure = {<herb>, <mineral>} }, focus = {},
salve = { applycure = {<salve>}, actions = {"apply <salve> to <where>"} } or more
than one of them: the dictionary's aff_defaults gives it the rest, and leaves
alone anything the entry does its own way. This plants bare entries in the
dictionary's source, and checks what each default does, that an entry's own
fields are kept, and, in every class, that each such affliction is complete and
that one a herb or a pipe cures names the mineral that goes with its herb. Each
salve's first command is the one it sends, and what svof rules out when it cures
nothing is for that salve and place. It also checks the afflictions that wait for
another to be cured before their salve, the seven that leave part of a focus's
default out on purpose, and what an affliction with levels gets on top: how it's
gained, lost and cured by level, and by applying health for a fracture. For what
rage cures, it checks when rage is used, and that the herb and focus wait for it.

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
    testpipe = { smoke = { smokecure = {'valerian', 'realgar'} } },
    testpipelevels = { count = 0, smoke = { smokecure = {'elm', 'cinnabar'} } },
    testownpipe = {
      smoke = {
        smokecure = {'elm', 'cinnabar'},
        isadvisable = function() return 'own advisable' end,
        oncompleted = function() return 'own smoked' end,
        onstart = function() return 'own start' end,
        empty = function() return 'own empty' end,
      },
    },
    testpipedefence = { smoke = { def = true, smokecure = {'skullcap', 'malachite'} } },
    testpipecheck = { smoke = { uncurable = true, smokecure = {'valerian', 'realgar'} } },
    testfracture = { count = 0, sip = { actions = {"apply health to torso"} } },
    testhead = { salve = { applycure = {'epidermal'}, actions = {"apply epidermal to head", "apply epidermal"} } },
    testbody = { salve = { applycure = {'mending'}, actions = {"apply mending to body"} } },
    testarms = { salve = { applycure = {'mending'}, actions = {"apply mending to arms"} } },
    testnowhere = { salve = { applycure = {'mending'}, actions = {"apply mending"} } },
    testcaloric = { salve = { applycure = {'caloric'}, actions = {"apply caloric to body"} } },
    testrestoration = { salve = { applycure = {'restoration'}, actions = {"apply restoration to legs"} } },
    testownwait = { salve = { applycure = {'restoration'}, actions = {"apply restoration to legs"} } },
    curingtestownwait = { waitingfor = { customwait = 4, onstart = function() end, oncompleted = function() return 'own wait' end } },
    testownrestoration = {
      salve = { applycure = {'restoration'}, actions = {"apply restoration to legs"}, oncompleted = function() return 'own applied' end },
    },
    testownsalve = {
      salve = {
        applycure = {'epidermal'},
        actions = {"apply epidermal to body"},
        isadvisable = function() return 'own advisable' end,
        oncompleted = function() return 'own applied' end,
        onstart = function() return 'own start' end,
        noeffect = function() return 'own noeffect' end,
        empty = function() return 'own empty' end,
      },
    },
    testsalvedefence = { salve = { def = true, applycure = {'caloric'}, actions = {"apply caloric to body"} } },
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

  -- what a focus cured, which whispering madness makes svof wait longer for:
  -- every entry says so, by the name that list has it under
  for name, entry in pairs(svo.dict) do
    if type(entry) == "table" and type(entry.focus) == "table" and name ~= "unknownmental"
      and not name:find("^test") then
      svo.addaffdict(entry)
      lost = {}
      entry.focus.oncompleted()
      eq(table.concat(lost, " "), name, name .. ": a focus for it says what it cured")
    end
  end
  for name in pairs(svo.madness_slows_focus) do
    eq(type(svo.dict[name]) == "table" and svo.dict[name].gone ~= nil, true, name .. ": madness slows it, and svof has it")
  end
  eq(svo.madness_slows_focus.inlove, true, "madness slows the game's lovers, which is inlove")
  eq(svo.madness_slows_focus.lovers, nil, "and not svof's lovers, which is lust")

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

do -- and for one a pipe cures
  local w = world.new({ patch = plant })
  local svo = w.svo
  local did = {}
  local function spy(t, field, label)
    local real = t[field]
    t[field] = function(...) did[#did + 1] = label return real(...) end
  end
  local function took() local all = table.concat(did, " ") did = {} return all end
  spy(svo, "lostbal_smoke", "balance")
  spy(svo, "updateaffcount", "level")
  spy(svo.sk, "valerian_smokepuff", "valerian")
  spy(svo.sk, "elm_smokepuff", "elm")
  spy(svo.empty, "smoke_valerian", "no-valerian")
  spy(svo.empty, "smoke_elm", "no-elm")
  for pipe, id in pairs({ valerian = 5678, elm = 1234 }) do
    svo.pipes[pipe].id, svo.pipes[pipe].lit, svo.pipes[pipe].puffs = id, true, 5
  end

  for name, pipe in pairs({ testpipe = "valerian", testpipelevels = "elm" }) do
    local smoke = svo.dict[name].smoke
    eq(smoke.isadvisable(), false, name .. ": not worth smoking for without it")
    svo.dict[name].aff.oncompleted()
    eq(not not svo.affs[name], true, name .. ": gaining it tracks it")
    eq(smoke.isadvisable(), true, name .. ": worth smoking for with it")
    svo.pipes[pipe].puffs = 0
    eq(smoke.isadvisable(), false, name .. ": not from an empty pipe of its own herb")
    svo.pipes[pipe].puffs = 5
    w.sent = {}
    smoke.onstart()
    eq(table.concat(w.sent, "; "), "smoke " .. svo.pipes[pipe].id, name .. ": it smokes its pipe")
    took()
    smoke.empty()
    eq(took(), "no-" .. pipe .. " balance " .. pipe, name .. ": smoking for nothing says so, and takes balance and a puff")
    smoke.oncompleted()
    eq(took(), (name == "testpipelevels" and "level " or "") .. "balance " .. pipe,
      name .. ": and so does a smoke that cures, telling scripts the level if it has one")
  end
  eq(svo.affs.testpipe, nil, "testpipe: smoking its pipe removes it")
  eq(svo.affs.testpipelevels ~= nil, true, "testpipelevels: a smoke that leaves some keeps it")
  svo.dict.testpipelevels.smoke.cured()
  eq(svo.affs.testpipelevels, nil, "testpipelevels: and one that leaves none removes it")
  eq(svo.dict.testpipelevels.count, 0, "testpipelevels: down to no level")
  eq(took(), "balance elm", "testpipelevels: and takes balance and a puff")
  svo.dict.testpipelevels.aff.oncompleted(2)
  local refuse = svo.gmcp_refuse_remove
  svo.gmcp_refuse_remove = function() return true end
  svo.dict.testpipelevels.smoke.cured()
  svo.gmcp_refuse_remove = refuse
  eq(svo.affs.testpipelevels ~= nil and svo.dict.testpipelevels.count, 2,
    "testpipelevels: but when GMCP still reports it, it keeps it and its level")
  svo.rmaff("testpipelevels")
  took()
  eq(svo.dict.testpipe.smoke.cured, nil, "testpipe: one without levels isn't given cured")
  svo.dict.testpipe.aff.oncompleted()
  svo.dict.testpipe.gone.oncompleted()
  eq(svo.affs.testpipe, nil, "testpipe: losing it removes it")
  eq(took(), "", "testpipe: and takes nothing")

  local own = svo.dict.testownpipe.smoke
  eq(own.isadvisable(), "own advisable", "an entry's own smoke.isadvisable is kept")
  eq(own.oncompleted(), "own smoked", "an entry's own smoke.oncompleted is kept")
  eq(own.onstart(), "own start", "an entry's own smoke.onstart is kept")
  eq(own.empty(), "own empty", "an entry's own smoke.empty is kept")
  for _, name in ipairs({ "testpipedefence", "testpipecheck" }) do
    eq(svo.dict[name].aff, nil, name .. ": gets no affliction")
    eq(svo.dict[name].smoke.onstart, nil, name .. ": nor a default")
  end
end

do -- two that say themselves when a pipe isn't worth smoking for them
  local svo = world.new({}).svo
  svo.pipes.valerian.id, svo.pipes.valerian.lit, svo.pipes.valerian.puffs = 1234, true, 5
  local hellsight, slickness = svo.dict.hellsight, svo.dict.slickness
  svo.addaffdict(hellsight)
  eq(hellsight.smoke.isadvisable(), true, "hellsight: worth smoking for")
  svo.addaffdict(svo.dict.inquisition)
  eq(hellsight.smoke.isadvisable(), false, "hellsight: but not during an inquisition")
  svo.addaffdict(slickness)
  eq(slickness.smoke.isadvisable(), true, "slickness: worth smoking for")
  svo.doaction(slickness.herb)
  eq(slickness.smoke.isadvisable(), false, "slickness: but not with its herb on the way")
end

do -- and for a fracture
  local w = world.new({ patch = plant })
  local svo = w.svo
  local entry, taken, emptied, told = svo.dict.testfracture, 0, 0, 0
  local lostbal_sip, torso = svo.lostbal_sip, svo.empty.apply_health_torso
  local updateaffcount = svo.updateaffcount
  svo.updateaffcount = function(...) told = told + 1 return updateaffcount(...) end
  svo.lostbal_sip = function(...) taken = taken + 1 return lostbal_sip(...) end
  svo.empty.apply_health_torso = function() emptied = emptied + 1 return torso() end
  svo.stats.hp, svo.conf.healthaffsabove = 70, 70
  eq(entry.sip.isadvisable(), false, "testfracture: not worth applying health for without it")
  entry.aff.oncompleted(2)
  eq(entry.sip.isadvisable(), true, "testfracture: worth applying health for with it")
  svo.stats.hp = 69
  eq(entry.sip.isadvisable(), false, "testfracture: but not below healthaffsabove")
  w.sent = {}
  entry.sip.onstart()
  eq(table.concat(w.sent, "; "), "apply health to torso", "testfracture: it applies health where the entry says")
  told = 0
  entry.sip.oncompleted()
  eq(entry.count, 2, "testfracture: an application that leaves some leaves the level to GMCP")
  eq(told, 1, "testfracture: and tells scripts the level")
  eq(taken, 1, "testfracture: and takes sip balance")
  entry.sip.noeffect()
  eq(taken, 2, "testfracture: so does one with no effect")
  eq(svo.affs.testfracture ~= nil, true, "testfracture: which keeps it")
  entry.sip.empty()
  eq(taken, 2, "testfracture: an unrecognised line takes nothing")
  entry.sip.fizzled()
  eq(taken, 3, "testfracture: a fizzled one takes sip balance")
  eq(emptied, 1, "testfracture: and says the torso has no fracture")
  entry.sip.cured()
  eq(svo.affs.testfracture, nil, "testfracture: one that leaves none removes it")
  eq(entry.count, 0, "testfracture: down to no level")
  eq(taken, 4, "testfracture: and takes sip balance")
  entry.aff.oncompleted(2)
  local refuse = svo.gmcp_refuse_remove
  svo.gmcp_refuse_remove = function() return true end
  entry.sip.cured()
  svo.gmcp_refuse_remove = refuse
  eq(svo.affs.testfracture ~= nil and entry.count, 2, "testfracture: but when GMCP still reports it, it keeps it and its level")

  for name, where in pairs({ skullfractures = "head", crackedribs = "torso", wristfractures = "arms", torntendons = "legs" }) do
    local sip, said = svo.dict[name].sip, {}
    for _, part in ipairs({ "head", "torso", "arms", "legs" }) do
      svo.empty["apply_health_" .. part] = function() said[#said + 1] = part end
    end
    w.sent = {}
    sip.onstart()
    eq(table.concat(w.sent, "; "), "apply health to " .. where, name .. ": it applies health to its own place")
    sip.fizzled()
    eq(table.concat(said, " "), where, name .. ": and a fizzled one says that place has no fracture")
  end
end

do -- and for one a salve cures
  local w = world.new({ patch = plant })
  local svo = w.svo
  local did = {}
  local function took() local all = table.concat(did, " ") did = {} return all end
  local lostbal_salve = svo.lostbal_salve
  svo.lostbal_salve = function(...) did[#did + 1] = "balance" return lostbal_salve(...) end
  for name, real in pairs(svo.empty) do
    if type(real) == "function" and (name:find("^apply_") or name:find("^noeffect_")) then
      svo.empty[name] = function(...) did[#did + 1] = name return real(...) end
    end
  end

  -- what it sends, what it runs when the game says it had no effect, and when no line is known
  local CASES = {
    testhead = { "apply epidermal to head", "balance apply_epidermal_head", "balance apply_epidermal_head" },
    testbody = { "apply mending to body", "balance apply_mending", "balance apply_mending" },
    testarms = { "apply mending to arms", "balance noeffect_mending_arms", "balance" },
    testnowhere = { "apply mending", "balance apply_mending", "balance apply_mending" },
    testcaloric = { "apply caloric to body", "balance", "balance" },
    testrestoration = { "apply restoration to legs", nil, "balance" },
  }
  for name, case in pairs(CASES) do
    local entry = svo.dict[name]
    eq(entry.salve.isadvisable(), false, name .. ": not worth a salve without it")
    entry.aff.oncompleted()
    eq(not not svo.affs[name], true, name .. ": gaining it tracks it")
    eq(not not entry.salve.isadvisable(), true, name .. ": worth a salve with it")
    w.sent = {}
    entry.salve.onstart()
    eq(table.concat(w.sent, "; "), case[1], name .. ": it applies its salve to its own place")
    took()
    eq(entry.salve.noeffect ~= nil, case[2] ~= nil, name .. ": restoration has no line for no effect, the others do")
    if case[2] then
      entry.salve.noeffect()
      eq(took(), case[2], name .. ": one with no effect takes balance and rules out what it could cure")
    end
    entry.salve.empty()
    eq(took(), case[3], name .. ": and one that shows no line")
    if name == "testrestoration" then
      eq(svo.actions.curingtestrestoration_waitingfor ~= nil, true, name .. ": which starts its own wait")
      svo.killaction(svo.dict.curingtestrestoration.waitingfor)
    end
    entry.aff.oncompleted()
    took()
    entry.salve.oncompleted()
    eq(took(), "balance", name .. ": one that works takes balance")
    eq(svo.affs[name] ~= nil, name == "testrestoration", name .. ": and removes it, but restoration works later")
    if name ~= "testrestoration" then entry.aff.oncompleted() end
    entry.gone.oncompleted()
    eq(svo.affs[name], nil, name .. ": losing it removes it")
    eq(took(), "", name .. ": and takes nothing")
  end
  eq(svo.actions.curingtestrestoration_waitingfor ~= nil, true, "testrestoration: applying it starts its own wait")

  -- its wait cures it outright, however it ends
  local wait = svo.dict.curingtestrestoration.waitingfor
  eq(wait.customwait, 6, "testrestoration: which lasts six seconds")
  for _, way in ipairs({ "oncompleted", "ontimeout", "noeffect" }) do
    svo.addaffdict(svo.dict.testrestoration)
    eq(type(wait[way]), "function", "testrestoration: its wait has " .. way)
    if type(wait[way]) == "function" then wait[way]() end
    eq(svo.affs.testrestoration, nil, "testrestoration: its wait's " .. way .. " removes it")
  end
  eq(svo.dict.curingtestownwait.waitingfor.oncompleted(), "own wait", "an entry's own wait is kept")
  eq(svo.dict.curingtestownwait.waitingfor.customwait, 4, "and how long it lasts")
  eq(svo.dict.curingtestownwait.waitingfor.ontimeout, nil, "and gets nothing it doesn't say")
  eq(svo.dict.curingtestownrestoration, nil, "one that says what applying it does gets no wait")
  eq(svo.dict.curingtesthead, nil, "nor does one another salve cures")

  local own = svo.dict.testownsalve.salve
  for field, said in pairs({ isadvisable = "own advisable", oncompleted = "own applied", onstart = "own start",
      noeffect = "own noeffect", empty = "own empty" }) do
    eq(own[field](), said, "an entry's own salve." .. field .. " is kept")
  end
  eq(svo.dict.testsalvedefence.aff, nil, "a salve that puts a defence up gets no affliction")
  eq(svo.dict.testsalvedefence.salve.onstart, nil, "nor a default")
end

do -- these say themselves when a salve isn't worth it, so the default would waste it
  local svo = world.new({}).svo
  local WAITS_ON = {
    mangledrightleg = "mutilatedleftleg", mangledleftleg = "mutilatedrightleg",
    mangledrightarm = "mutilatedleftarm", mangledleftarm = "mutilatedrightarm",
    crippledrightleg = "parestolegs", crippledleftleg = "parestolegs",
    crippledrightarm = "parestoarms", crippledleftarm = "parestoarms",
    unknowncrippledlimb = "parestoarms", unknowncrippledarm = "parestoarms", unknowncrippledleg = "parestolegs",
    heartseed = "mildtrauma", calcifiedtorso = "mildtrauma", hypothermia = "mildtrauma",
    calcifiedskull = "damagedhead", stuttering = "tonguetied", frozen = "hypothermia", shivering = "frozen",
  }
  for name, other in pairs(WAITS_ON) do
    svo.addaffdict(svo.dict[name])
    eq(svo.dict[name].salve.isadvisable() and true, true, name .. ": worth a salve")
    svo.addaffdict(svo.dict[other])
    eq(svo.dict[name].salve.isadvisable(), false, name .. ": but not with " .. other)
    svo.rmaff({ name, other })
  end
end

-- what restoration leaves behind, and nothing for the ones it cures outright
local LEAVES = { mangledhead = "damagedhead", serioustrauma = "mildtrauma", laceratedthroat = "slashedthroat" }
for _, limb in ipairs({ "leftarm", "rightarm", "leftleg", "rightleg" }) do
  LEAVES["mutilated" .. limb], LEAVES["mangled" .. limb] = "mangled" .. limb, "crippled" .. limb
end

-- the counted ones that aren't levels, and the burns, which keep their own
local NO_LEVELS = {
  ablaze = true, bleeding = true, paradox = true, unknownany = true, unknownmental = true, unknowncure = true,
  unknowncrippledlimb = true, unknowncrippledarm = true, unknowncrippledleg = true,
}
-- one herb cures every level of these, so their entries say so themselves
local CURES_ALL_LEVELS = { unweavingbody = true, unweavingmind = true, crescendo = true }
-- what a salve with no effect rules out. Nothing for caloric
local RULED_OUT = {
  ["apply epidermal to head"] = "apply_epidermal_head", ["apply epidermal to body"] = "apply_epidermal_body",
  ["apply mending to head"] = "apply_mending_head", ["apply mending to body"] = "apply_mending",
  ["apply mending to arms"] = "noeffect_mending_arms", ["apply mending to legs"] = "noeffect_mending_legs",
  ["apply mending"] = "apply_mending", ["apply caloric to body"] = "",
}
for _, class in ipairs(classes) do
  local w = world.new({ class = class })
  local svo = w.svo
  local seen, focuses, levels, pipes, salves = 0, 0, 0, 0, 0
  local said, lost = {}, 0
  for handler, real in pairs(svo.empty) do
    if type(real) == "function" and (handler:find("^apply_") or handler:find("^noeffect_")) then
      svo.empty[handler] = function() said[#said + 1] = handler end
    end
  end
  svo.lostbal_salve = function() lost = lost + 1 end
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
    local smoke = type(entry) == "table" and entry.smoke
    if smoke and smoke.smokecure and not smoke.def and not smoke.uncurable then
      pipes = pipes + 1
      local label = class .. ": " .. name
      for _, field in ipairs({ "isadvisable", "oncompleted", "onstart", "empty" }) do
        eq(type(smoke[field]), "function", label .. "'s smoke." .. field)
      end
      eq(type(entry.aff and entry.aff.oncompleted), "function", label .. "'s aff.oncompleted")
      eq(type(entry.gone and entry.gone.oncompleted), "function", label .. "'s gone.oncompleted")
      local herb = smoke.smokecure[1]
      eq(type(svo.empty["smoke_" .. herb]), "function", label .. "'s pipe, " .. herb .. ", has an empty-cure handler")
      eq(svo.rift.herb_conversions[herb], smoke.smokecure[2], label .. "'s mineral goes with its herb")
    end
    local salve = type(entry) == "table" and entry.salve
    if salve and salve.applycure and not salve.def then
      salves = salves + 1
      local label = class .. ": " .. name
      local what, where = salve.applycure[1], salve.actions[1]:match(" to (%w+)$")
      for _, field in ipairs({ "isadvisable", "oncompleted", "onstart", "empty" }) do
        eq(type(salve[field]), "function", label .. "'s salve." .. field)
      end
      eq(type(entry.aff and entry.aff.oncompleted), "function", label .. "'s aff.oncompleted")
      eq(type(entry.gone and entry.gone.oncompleted), "function", label .. "'s gone.oncompleted")
      eq(salve.actions[1], "apply " .. what .. (where and " to " .. where or ""), label .. "'s command is for its own salve")
      w.sent = {}
      salve.onstart()
      eq(table.concat(w.sent, "; "), salve.actions[1], label .. ": it sends its command")
      if what == "restoration" then
        eq(type((svo.dict["curing" .. name] or {}).waitingfor), "table", label .. " has a wait for restoration to work")
        eq(svo.dict["curing" .. name].waitingfor.customwait, name:find("^paresto") and 4 or 6, label .. ": how long it waits")
        svo.reset.affs()
        svo.addaffdict(entry)
        svo.dict["curing" .. name].waitingfor.oncompleted()
        local left = {}
        for aff in pairs(svo.affs) do left[#left + 1] = aff end
        eq(table.concat(left, " "), LEAVES[name] or "", label .. ": what restoration leaves")
        svo.reset.affs()
        svo.addaffdict(entry)
        svo.doaction(svo.dict["curing" .. name].waitingfor)
        eq(type(svo.actions["curing" .. name .. "_waitingfor"]), "table", label .. ": waiting")
        svo.valid.restoration_noeffect()
        svo.lifevision.validate()
        eq(svo.actions["curing" .. name .. "_waitingfor"], nil, label .. ": restoration with no effect ends the wait")
        eq(svo.affs[name], nil, label .. ": and svof no longer tracks it")
      else
        eq(type(salve.noeffect), "function", label .. "'s salve.noeffect")
        said = {}
        salve.noeffect()
        eq(table.concat(said, " "), RULED_OUT[salve.actions[1]], label .. ": one with no effect rules out what it could cure")
        -- one with no line took the balance; off a limb it rules out what it could cure too
        said, lost = {}, 0
        salve.empty()
        eq(lost, 1, label .. ": one with no line takes salve balance")
        -- unknowncrippledlimb's is its own: no line doesn't say which limb was cured
        local limb = what == "mending" and (where == "arms" or where == "legs") or name == "unknowncrippledlimb"
        eq(table.concat(said, " "), limb and "" or RULED_OUT[salve.actions[1]], label .. ": and rules out what it could cure, off a limb")
        svo.addaffdict(entry)
        lost = 0
        salve.oncompleted()
        eq(lost, 1, label .. ": a cure takes salve balance")
        eq(svo.affs[name], nil, label .. ": and removes it")
        svo.rmaff(name)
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
  eq(pipes, 9, class .. ": the pipe-cured afflictions are read")
  eq(salves, 39, class .. ": the salve-cured afflictions are read")
  eq(levels, 15, class .. ": the afflictions with levels are read")
end

-- what rage cures: no bellwort and no focus for it while rage is due, in a class
-- with rage, and a rage that cured nothing shows that you have none of them. Not
-- pyre: AFFLICTION SHOW gives it NoRandomCure
local RAGE = { generosity = true, inlove = true, justice = true, pacifism = true, peace = true }
for class, rages in pairs({ Infernal = true, Paladin = true, Runewarden = true, Unnamable = true, Occultist = false }) do
  local w = world.new({ class = class })
  local svo = w.svo
  eq(svo.dict.rage ~= nil, rages, class .. ": has rage")
  for name, entry in pairs(svo.dict) do eq(type(entry) == "table" and entry.rage or nil, RAGE[name], class .. ": rage cures " .. name) end
  svo.conf.rage, svo.bals.rage, svo.defc.dragonform = true, true, false
  svo.can_usemana = function() return true end
  -- in place of the strategies in 'Rage curing strats', to say when rage is due
  local due
  svo.rage = { testing = { function() return due end } }
  if rages then
    due = true
    eq(svo.dict.rage.misc.isadvisable(), false, class .. ": no rage for nothing")
    svo.addaffdict(svo.dict.paralysis)
    eq(svo.dict.rage.misc.isadvisable(), false, class .. ": nor for what it doesn't cure")
    svo.rmaff("paralysis")
    svo.addaffdict(svo.dict.pyre)
    eq(svo.dict.rage.misc.isadvisable(), false, class .. ": nor for pyre")
    svo.addaffdict(svo.dict.peace)
    eq(svo.dict.rage.misc.isadvisable(), true, class .. ": but for peace beside it")
    eq(svo.dict.pyre.herb.isadvisable(), true, class .. ": and pyre's bellwort doesn't wait")
    svo.rmaff({ "pyre", "peace" })
    -- nor when it can't fire, and then the herb doesn't wait on it
    svo.addaffdict(svo.dict.peace)
    local can_usemana = svo.can_usemana
    for _, case in ipairs({
      { "conf.rage", function() svo.conf.rage = false end },
      { "bals.rage", function() svo.bals.rage = false end },
      { "defc.dragonform", function() svo.defc.dragonform = true end },
      { "can_usemana", function() svo.can_usemana = function() return false end end },
    }) do
      local off, set = case[1], case[2]
      set()
      eq(svo.dict.rage.misc.isadvisable(), false, class .. ": no rage with " .. off .. " against it")
      eq(svo.dict.peace.herb.isadvisable(), true, class .. ": bellwort for peace with " .. off .. " against rage")
      svo.conf.rage, svo.bals.rage, svo.defc.dragonform, svo.can_usemana = true, true, false, can_usemana
    end
    svo.rmaff("peace")
  end
  due = false
  svo.addaffdict(svo.dict.pyre)
  eq(svo.dict.pyre.herb.isadvisable() and true or false, true, class .. ": bellwort for pyre")
  svo.rmaff("pyre")
  eq(svo.dict.pyre.herb.isadvisable(), false, class .. ": no bellwort for pyre without it")
  for name in pairs(RAGE) do
    local entry = svo.dict[name]
    svo.addaffdict(entry)
    for _, ready in ipairs({ true, false }) do
      due = ready
      local label = class .. ": " .. name .. (ready and " with" or " without") .. " rage due"
      if rages then eq(svo.dict.rage.misc.isadvisable() and true or false, ready, label .. ", rage") end
      for _, balance in ipairs({ "herb", "focus" }) do
        if entry[balance] then
          eq(entry[balance].isadvisable() and true or false, not (rages and ready), label .. ", " .. balance)
        end
      end
    end
    svo.rmaff(name)
    eq(entry.herb.isadvisable(), false, class .. ": no herb for " .. name .. " without it")
  end
  if rages then
    for name in pairs(RAGE) do svo.addaffdict(svo.dict[name]) end
    svo.addaffdict(svo.dict.paralysis)
    svo.addaffdict(svo.dict.pyre)
    svo.dict.rage.misc.empty()
    for name in pairs(RAGE) do eq(svo.affs[name], nil, class .. ": " .. name .. " is gone once rage cures nothing") end
    eq(svo.affs.paralysis ~= nil, true, class .. ": and paralysis stays")
    eq(svo.affs.pyre ~= nil, true, class .. ": and so does pyre")
    eq(svo.bals.rage, false, class .. ": which takes rage balance")
  end
end

if #failures > 0 then
  for _, f in ipairs(failures) do print("FAIL: " .. f) end
  print(string.format("%d checks, %d failures", checks, #failures))
  os.exit(1)
end
print(string.format("%d checks, 0 failures", checks))
print("ALL PASS")
