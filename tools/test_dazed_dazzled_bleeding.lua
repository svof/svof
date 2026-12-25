--[[
dazed, dazzled and internalbleeding, which svof left out though the game has a
cure for each (AFFLICTION SHOW, captured 2026-10-20,
claude-notes/reference/affliction_show.lua): elm for dazed, mending to the head
or 60 seconds for dazzled, and restoration to the body for internalbleeding.

It runs svof's real loaders through tools/svof_world.lua, and the scripts of
svof's own trigger items, found by name, with their patterns checked against
the game's lines.

  lua tools/test_dazed_dazzled_bleeding.lua
]]

local world = dofile("tools/svof_world.lua")
local GENERAL = "src/triggers/svo (aliases, triggers)/svo/General/"

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

local function read(path)
  local f = assert(io.open(path, "r"))
  local s = f:read("*a")
  f:close()
  return (s:gsub("\r\n", "\n"))
end

-- the script of the trigger item in folder that's called name, once its
-- pattern is checked to be exactly line
local function item(folder, name, line)
  local json = read(GENERAL .. folder .. "triggers.json")
  local at = json:find('"name": "' .. name .. '"', 1, true)
  eq(at ~= nil, true, name .. " is an item")
  local patterns = at and json:match('"patterns": (%b[])', at) or ""
  eq(patterns:match('"pattern": "(.-)",\n'), line, name .. "'s line")
  eq(select(2, patterns:gsub('"pattern"', "")), 1, name .. " has one pattern")
  eq(patterns:match('"type": "(.-)"'), "exactMatch", name .. " takes the whole line")
  return read(GENERAL .. folder .. name:gsub(" ", "_") .. ".lua")
end

local function has(svo, aff) return svo.affs[aff] ~= nil end

local function gmcp_add(w, name)
  w.env.gmcp.Char.Afflictions.Add = { name = name, cure = "", desc = "" }
  w.svo.signals.gmcpcharafflictionsadd:emit()
end
local function gmcp_remove(w, name)
  w.env.gmcp.Char.Afflictions.Remove = { name }
  w.svo.signals.gmcpcharafflictionsremove:emit()
end

local DAZED = "You are no longer dazed."
local DAZZLED = "Your head clears and you are no longer dazzled."
local FADED = "The affects of the dazzling wear off."
local CLOTTED = "Your pulse strengthens as your damaged arteries clot over and your internal bleeding ceases."

for _, case in ipairs({
  { "dazed", "smoke", "daz", "dazed.", "smoke 1234" },
  { "dazzled", "salve", "dazz", "dazzled.", "apply mending to head" },
  { "internalbleeding", "salve", "ible", "suffering from massive internal bleeding.", "apply restoration to torso" },
}) do
  local aff, balance, tag, diag, command = case[1], case[2], case[3], case[4], case[5]
  local w = world.new()
  local svo = w.svo
  eq(svo.dict.sstosvoa[aff], aff, aff .. ": GMCP's is svof's")
  eq(svo.dict[aff].prompttag, tag, aff .. ": its @affs tag")
  gmcp_add(w, aff)
  eq(has(svo, aff), true, aff .. ": GMCP adds it")
  gmcp_remove(w, aff)
  eq(has(svo, aff), false, aff .. ": and takes it off")
  w.run(item("", aff, diag), "diag")
  eq(svo.sk.diag_list[aff], true, aff .. ": DIAGNOSE reports it")

  svo.pipes.elm.id, svo.pipes.elm.lit, svo.pipes.elm.puffs = 1234, true, 5
  svo.addaffdict(svo.dict[aff])
  eq(not not svo.dict[aff][balance].isadvisable(), true, aff .. ": its cure is advisable")
  svo.rmaff(aff)
  eq(not not svo.dict[aff][balance].isadvisable(), false, aff .. ": and isn't without it")
  w.sent = {}
  svo.dict[aff][balance].onstart()
  eq(w.sent[1], command, aff .. ": what svof sends for it")
end
eq(world.new().svo.dict.dazed.smoke.smokecure[1], "elm", "dazed: elm")

-- the cure lines, with svof's own cure in flight
for _, case in ipairs({ { "dazed", "smoke", "svo cured dazed", DAZED }, { "dazzled", "salve", "svo cured dazzled", DAZZLED } }) do
  local aff, balance, name, line = case[1], case[2], case[3], case[4]
  local w = world.new()
  local svo = w.svo
  svo.addaffdict(svo.dict[aff])
  svo.doaction(svo.dict[aff][balance])
  w.run(item("", name, line), name)
  w.prompt()
  eq(has(svo, aff), false, aff .. ": its cure line takes it off")
  eq(svo.bals[balance], false, aff .. ": and the balance is used")
end

-- the game picks which affliction a cure takes: svof's went for another
for _, case in ipairs({ { "dazed", "deadening", "smoke", "svo cured dazed", DAZED },
    { "dazzled", "crushedthroat", "salve", "svo cured dazzled", DAZZLED } }) do
  local aff, other, balance, name, line = case[1], case[2], case[3], case[4], case[5]
  local w = world.new()
  local svo = w.svo
  svo.addaffdict(svo.dict[aff])
  svo.addaffdict(svo.dict[other])
  svo.doaction(svo.dict[other][balance])
  w.run(item("", name, line), name)
  w.prompt()
  eq(has(svo, aff), false, aff .. ": its line takes it off, with svof's cure for " .. other)
  eq(has(svo, other), true, aff .. ": and leaves " .. other)
  eq(svo.doingaction(other), false, aff .. ": whose cure isn't in flight any more")
  eq(svo.bals[balance], false, aff .. ": and the balance is used, as with its own")
end

-- the lines of a tree touch and of a cure svof didn't send
for _, case in ipairs({ { "dazed", DAZED }, { "dazzled", DAZZLED } }) do
  local aff, line = case[1], case[2]
  eq(item("Tree cures/", "svo cure " .. aff .. " tree", line), "svo.valid.tree_cured('" .. aff .. "')", aff .. ": a tree cures it")
  eq(item("General cures/", "svo cure " .. aff .. " generic", line), "svo.valid.generic('" .. aff .. "')", aff .. ": a passive cure does")
  local w = world.new()
  w.svo.addaffdict(w.svo.dict[aff])
  eq(table.concat(w.svo.gettreeableaffs(), ","), aff, aff .. ": the tree is worth touching for it")
end

do -- no random cure takes internal bleeding
  local svo = world.new().svo
  svo.addaffdict(svo.dict.internalbleeding)
  eq(table.concat(svo.gettreeableaffs(), ","), "", "internalbleeding: the tree can't cure it")
end

do -- dazzled's 60 seconds
  local w = world.new()
  local svo = w.svo
  gmcp_add(w, "dazzled")
  gmcp_remove(w, "dazzled")
  eq(svo.actions.dazzled_waitingfor, nil, "dazzled: losing it stops its time")
  svo.addaffdict(svo.dict.dazzled)
  w.advance(59)
  eq(has(svo, "dazzled"), true, "dazzled: it's still there after 59s")
  w.advance(2) -- and what svof adds to every wait
  eq(has(svo, "dazzled"), false, "dazzled: and gone after 60s")

  svo.addaffdict(svo.dict.dazzled)
  w.run(item("", "svo dazzled woreoff", FADED), "woreoff")
  w.prompt()
  eq(has(svo, "dazzled"), false, "dazzled: its wore-off line takes it off")
  eq(w.inflight(), "", "dazzled: with nothing left in flight")
end

do -- the one line for internal bleeding ending, with and without a restoration in progress
  local cured = item("", "svo cure internalbleeding", CLOTTED)
  for _, applied in ipairs({ true, false }) do
    local w = world.new()
    local svo = w.svo
    svo.addaffdict(svo.dict.internalbleeding)
    svo.addaffdict(svo.dict.mildtrauma)
    if applied then svo.doaction(svo.dict.curinginternalbleeding.waitingfor) end
    w.run(cured, "cured")
    w.prompt()
    local how = applied and "a restoration in progress" or "none"
    eq(has(svo, "internalbleeding"), false, "internalbleeding: its line takes it off, with " .. how)
    eq(has(svo, "mildtrauma"), true, "internalbleeding: and leaves the torso's damage, with " .. how)
    eq(w.inflight(), "", "internalbleeding: with nothing left in flight, with " .. how)
  end
end

do -- a cure that cured nothing rules them out
  local svo = world.new().svo
  svo.addaffdict(svo.dict.dazed)
  svo.empty.smoke_elm()
  eq(has(svo, "dazed"), false, "dazed: an empty elm rules it out")
  svo.addaffdict(svo.dict.dazzled)
  svo.empty.apply_mending_head()
  eq(has(svo, "dazzled"), false, "dazzled: an empty mending to the head does")
end

-- who cures them with serverside on. The game cured them before svof had them, and an
-- update gives each to whoever cured the one with the same cure
do
  local function loaded(saved)
    local svo = world.new().svo
    for k in pairs(svo.serverignore) do svo.serverignore[k] = nil end
    for k, v in pairs(saved) do svo.serverignore[k] = v end
    svo.setup_default_serverignore()
    return svo
  end
  local svo = loaded({})
  eq(svo.serverignore.dazzled, true, "serverside: dazzled is the game's in a new list")
  eq(svo.serverignore.dazed, true, "serverside: and dazed")
  eq(svo.serverignore.internalbleeding, true, "serverside: and internalbleeding")

  svo = loaded({ deadening = true, crushedthroat = true, serioustrauma = true, aeon = true })
  eq(svo.serverignore.dazed, true, "serverside: a saved list leaves dazed to the game, as deadening")
  eq(svo.serverignore.internalbleeding, true, "serverside: and internalbleeding, as serioustrauma")
  eq(svo.serverignore.dazzled, true, "serverside: and dazzled, as crushedthroat")

  svo = loaded({ aeon = true })
  eq(svo.serverignore.dazed, false, "serverside: dazed is svof's where deadening was")
  eq(svo.serverignore.dazzled, false, "serverside: and dazzled where crushedthroat was")
  eq(svo.serverignore.internalbleeding, false, "serverside: and internalbleeding where serioustrauma was")

  for _, aff in ipairs({ "dazed", "dazzled", "internalbleeding" }) do
    svo = loaded({ deadening = true, crushedthroat = true, serioustrauma = true })
    svo.unsetserverignore(aff)
    eq(loaded(svo.serverignore).serverignore[aff], false, "serverside: " .. aff .. " given to svof stays svof's at the next login")
  end
  svo.unsetserverignore("deadening")
  eq(svo.serverignore.deadening, nil, "serverside: any other is taken off the list, as before")
end

-- importing a priority list, as test_concussion does
local function import(text)
  local w = world.new()
  local path = "test_dazed.tmp"
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
  w.env.invokeFileDialog = function() return path end
  local attributes = w.env.lfs.attributes
  w.env.lfs.attributes = function(p) if p == path then return {} end return attributes(p) end
  -- prio.import reads the list with Lua 5.1's loadstring and setfenv
  if not w.env.loadstring then
    w.env.loadstring = function(code, name) return load(code, name) end
    w.env.setfenv = function(fn, env) debug.setupvalue(fn, 1, env) return fn end
  end
  local done, ok = pcall(w.svo.prio.import, nil, false, false)
  w.env.lfs.attributes = attributes
  io.input(io.stdin)
  collectgarbage()
  os.remove(path)
  if not done then error(ok, 0) end
  eq(ok, true, "the list imports")
  return w.svo.dict
end

-- each sits between the same two in the default list and in one saved before
-- svof had it
local DEFAULT = read("src/resources/default_prios")
local without = DEFAULT
for _, name in ipairs({ "dazed", "dazzled", "internalbleeding" }) do
  without = without:gsub('\n  "' .. name .. '",', ""):gsub("\n  %[%d+%] = \"" .. name .. "_%a+\",", "")
end
eq(without:find("dazed", 1, true) or without:find("dazzled", 1, true) or without:find("internalbleeding", 1, true), nil,
  "the saved list has none of them")
eq(read("default_prios"), DEFAULT, "both copies of the default list are the same")
for which, text in pairs({ default = DEFAULT, saved = without }) do
  local d = import(text)
  local function between(field, low, mid, high)
    local function n(t) return d[t[1]][t[2]][field] end
    eq(n(low) < n(mid) and n(mid) < n(high), true,
      string.format("%s list: %s goes between %s and %s (%s)", which, mid[1], low[1], high[1], field))
  end
  between("aspriority", { "rebounding", "smoke" }, { "dazed", "smoke" }, { "deadening", "smoke" })
  between("aspriority", { "frozen", "salve" }, { "dazzled", "salve" }, { "slashedthroat", "salve" })
  between("aspriority", { "serioustrauma", "salve" }, { "internalbleeding", "salve" }, { "mutilatedrightarm", "salve" })
  between("spriority", { "doparry", "physical" }, { "dazed", "smoke" }, { "deathsight", "physical" })
  between("spriority", { "shield", "physical" }, { "dazzled", "salve" }, { "meditate", "physical" })
  between("spriority", { "confusion", "focus" }, { "internalbleeding", "salve" }, { "claustrophobia", "focus" })
end

print(string.format("%d checks, %d failures", checks, #failures))
for _, f in ipairs(failures) do print("FAIL: " .. f) end
if #failures > 0 then os.exit(1) end
print("ALL PASS")
