--[[
Logic-level test of what a class change leaves in serverside's two
curingsets, normal and slowcuring.

svof keeps svof's priorities in two curingsets and switches to slowcuring in
aeon and retardation. On a class change it resets the serverside priorities,
so serverside stops keeping up the old class's defences, then reloads and
sends the new class's. The reset only reached the curingset in use, normal
outside aeon, so slowcuring kept the old class's defences on its list:
serverside tried to raise them the moment aeon or retardation switched to
it. svof cannot take them off afterwards, since the new class's dictionary
doesn't have them. In aeon it was the other way round: normal kept them.

The reset clears both curingsets now. That exposed a second fault: in slow
curing, svof sent normal's priorities without switching curingsets, so they
landed in slowcuring and normal, cleared by a class change in aeon, got
nothing back. They switch to normal and back now, the way slowcuring's
priorities already switched to slowcuring and back outside it.

Clearing both also left slowcuring curing in the game's default order until
the next keepup, ignore or defence mode change, which was the first thing to
resend anything. The class change resends the new class's priorities itself
now, with the health and mana order. The test compares each curingset's
affliction priorities with a fresh Druid sync's, then makes a keepup change
and checks both curingsets got that too.

This runs all 23 real loaders through tools/svof_world.lua, turns serverside
on for a Magi with three Magi defences on keepup, changes class to Druid
with svo.classchange, in and out of aeon, and replays everything svof sent
through a model of the game's curingsets: which one is in use, and each
one's defence and affliction priorities. The model is this test's reading of
CURING PRIORITY and CURINGSET, not the game's code, so it proves what svof
sends, not what the game does with it.

With serverside off, a class change resets only the defence list and leaves
the affliction priorities the player set in the game; the last two blocks
check that and that serverside on still resets both.

Run: lua tools/test_classchange_curingsets.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function check(desc, ok, detail)
  checks = checks + 1
  if not ok then failures[#failures + 1] = desc .. (detail and (": " .. detail) or "") end
end

-- ===== the game's curingsets, as this test reads the commands =====

local function new_server()
  local sets = {}
  local server = { current = "normal" }
  local function set(name)
    sets[name] = sets[name] or { defences = {}, affs = {} }
    return sets[name]
  end
  server.set = set

  -- "name words 3 other 4" or "name reset": a name runs until a number or reset
  local function pairs_of(rest)
    local out, name = {}, {}
    for word in rest:gmatch("%S+") do
      if tonumber(word) or word == "reset" then
        out[#out + 1] = { table.concat(name, " "), word }
        name = {}
      else
        name[#name + 1] = word
      end
    end
    return out
  end

  function server.command(cmd)
    local lower = cmd:lower()
    local switch = lower:match("^curingset switch (%S+)$")
    if switch then server.current = switch return end
    if lower:match("^curingset new ") then set(lower:match("^curingset new (%S+)$")) return end

    local s = set(server.current)
    local rest = lower:match("^curing priority defence (.*)$")
    if rest then
      if rest == "list reset" then s.defences = {} return end
      for _, p in ipairs(pairs_of(rest)) do
        if p[2] == "reset" then s.defences[p[1]] = nil else s.defences[p[1]] = tonumber(p[2]) end
      end
      return
    end
    rest = lower:match("^curing priority (.*)$")
    if rest then
      if rest == "reset" then s.affs = {} return end
      for _, p in ipairs(pairs_of(rest)) do
        if p[1] == "" and p[2] == "reset" then s.affs = {} else s.affs[p[1]] = p[2] end
      end
    end
  end

  return server
end

-- svof holds back a priority command when it has sent several within a
-- second, so let every timer it has set run
local function settle(w)
  for _ = 1, 10 do w.advance(2) end
end

local function replay(w, server, from)
  for i = from or 1, #w.sent do server.command(w.sent[i]) end
  return #w.sent + 1
end

-- the defences on a curingset's list that the current class's svof doesn't
-- know as a defence, sorted
local function foreign(w, defences)
  local known = {}
  for action, entry in pairs(w.svo.dict) do
    for _, bal in pairs(entry) do
      if type(bal) == "table" and bal.def then known[(entry.gamename or action):lower()] = true end
    end
  end
  local out = {}
  for name in pairs(defences) do if not known[name] then out[#out + 1] = name end end
  table.sort(out)
  return out
end

local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

-- ===== a Magi on serverside, changing to Druid =====

-- svof's names, and the game's, which the curingsets hold
local MAGI_DEFS = { "stoneskin", "reflection", "diamondskin" }
local MAGI_GAMENAMES = { "stoneskin", "reflections", "diamondskin" }
-- and one every class has, which the Druid puts on keepup after the change
local GENERAL_DEF = "deathsight"
-- each curingset's affliction priority count from a fresh Druid sync
local druid_affs = {}

local function magi_on_serverside()
  local w = world.new({ class = "Magi" })
  local svo = w.svo
  -- Mudlet hands svof's own events to svo.events through the svo_events
  -- handler, which the world only records. A class change needs it: "svo
  -- system loaded" retakes serverside's blank snapshot from the new
  -- dictionary, and without it the next resync reads the old class's.
  local recorded = w.env.raiseEvent
  w.env.raiseEvent = function(name, ...)
    recorded(name, ...)
    w.svo.events(name, ...)
  end
  for _, def in ipairs(MAGI_DEFS) do
    svo.defkeepup[svo.defs.mode][def] = true
  end
  svo.conf.serverside = true
  svo.signals["svo config changed"]:emit("serverside")
  settle(w)
  return w
end

local function run(in_aeon)
  local label = in_aeon and "in aeon" or "out of aeon"
  local w = magi_on_serverside()
  local server = new_server()
  local next_sent = replay(w, server)

  -- the setup put the Magi defences in both curingsets, or the rest proves nothing
  for _, name in ipairs({ "normal", "slowcuring" }) do
    for _, def in ipairs(MAGI_GAMENAMES) do
      check(label .. ": Magi " .. name .. " keeps up " .. def, server.set(name).defences[def] ~= nil)
    end
  end

  if in_aeon then
    -- aeon itself, not sys.sync alone: the class change's reload sets sync
    -- again from the afflictions it keeps
    w.svo.addaffdict(w.svo.dict.aeon)
    w.svo.sk.checkaeony()
    settle(w)
    next_sent = replay(w, server, next_sent)
    check(label .. ": slowcuring in use before the class change", server.current == "slowcuring", server.current)
  end

  local changed_from = next_sent
  w.svo.classchange("Druid")
  settle(w)
  next_sent = replay(w, server, next_sent)

  check(label .. ": svof is Druid", w.svo.me.class == "Druid", tostring(w.svo.me.class))
  for _, name in ipairs({ "normal", "slowcuring" }) do
    local left = foreign(w, server.set(name).defences)
    check(label .. ": no Magi defences left in " .. name, #left == 0, table.concat(left, ", "))
    -- the class change resends the new class's priorities itself, so
    -- neither curingset cures in the game's default order until the next
    -- keepup or ignore change
    local got, want = count(server.set(name).affs), druid_affs[name]
    check(label .. ": Druid " .. name .. " gets its affliction priorities at the change",
      want > 0 and got == want, ("%d, a fresh Druid sync sends %d"):format(got, want))
  end
  local healthormana = false
  for i = changed_from, #w.sent do
    local cmd = w.sent[i]:lower()
    if cmd == "curing priority health" or cmd == "curing priority mana" then healthormana = true end
  end
  check(label .. ": the class change resends the health or mana order", healthormana)

  -- the next keepup, ignore or defence mode change diffs against what the
  -- class change sent, and must reach both curingsets too
  local svo = w.svo
  svo.defkeepup[svo.defs.mode][GENERAL_DEF] = true
  svo.signals["svo keepup changed"]:emit(svo.defs.mode, GENERAL_DEF, true)
  settle(w)
  replay(w, server, next_sent)
  for _, name in ipairs({ "normal", "slowcuring" }) do
    check(label .. ": Druid " .. name .. " keeps up " .. GENERAL_DEF,
      server.set(name).defences[GENERAL_DEF] ~= nil)
    check(label .. ": Druid " .. name .. " has affliction priorities", next(server.set(name).affs) ~= nil)
    local left = foreign(w, server.set(name).defences)
    check(label .. ": still no Magi defences in " .. name, #left == 0, table.concat(left, ", "))
  end
  check(label .. ": the curingset in use is unchanged",
    server.current == (in_aeon and "slowcuring" or "normal"), server.current)
end

-- what each curingset holds once a Druid turns serverside on, to compare the
-- class change's resend against
do
  local w = world.new({ class = "Druid" })
  w.svo.conf.serverside = true
  w.svo.signals["svo config changed"]:emit("serverside")
  settle(w)
  local server = new_server()
  replay(w, server)
  for _, name in ipairs({ "normal", "slowcuring" }) do druid_affs[name] = count(server.set(name).affs) end
end

run(false)
run(true)

-- ===== logging in: nothing leaves the sync stuck =====

-- sk.updateserversideprios returns early while svo.logging_in is set. It has
-- to clear sk.priochangetimer when it does, or handleserversideswitch never
-- starts another and no later change reaches serverside.
local function next_keepup_reaches_both(label, w, from)
  local svo, server = w.svo, new_server()
  check(label .. ": the sync isn't left pending", svo.sk.priochangetimer == nil, tostring(svo.sk.priochangetimer))
  svo.logging_in = false
  svo.defkeepup[svo.defs.mode][GENERAL_DEF] = true
  svo.signals["svo keepup changed"]:emit(svo.defs.mode, GENERAL_DEF, true)
  settle(w)
  replay(w, server, from)
  for _, name in ipairs({ "normal", "slowcuring" }) do
    check(label .. ": the next keepup change reaches " .. name, server.set(name).defences[GENERAL_DEF] ~= nil)
  end
end

do
  local label = "class change while logging in"
  local w = magi_on_serverside()
  local from = #w.sent + 1
  w.svo.logging_in = true
  w.svo.classchange("Druid")
  settle(w)
  local healthormana = false
  for i = from, #w.sent do
    local cmd = w.sent[i]:lower()
    if cmd == "curing priority health" or cmd == "curing priority mana" then healthormana = true end
  end
  check(label .. ": no health or mana order sent yet", not healthormana)
  next_keepup_reaches_both(label, w, from)
end

do
  local label = "keepup change while logging in"
  local w = magi_on_serverside()
  local from = #w.sent + 1
  local svo = w.svo
  svo.logging_in = true
  svo.signals["svo keepup changed"]:emit(svo.defs.mode, "stoneskin", false)
  settle(w)
  next_keepup_reaches_both(label, w, from)
end

-- ===== serverside off: a class change sends no curingset switch =====

do
  local w = world.new({ class = "Magi" })
  w.svo.classchange("Druid")
  settle(w)
  local switched = {}
  for _, cmd in ipairs(w.sent) do
    if cmd:lower():find("curingset", 1, true) then switched[#switched + 1] = cmd end
  end
  check("serverside off: no curingset command", #switched == 0, table.concat(switched, "; "))
end

-- ===== the reset: affliction numbers stay the player's with serverside off =====

-- the game keeps trying the old class's defences, so the defence list is
-- reset either way. The affliction numbers don't have that problem and
-- nothing sends them back with serverside off, so only serverside on resets
-- them. Serverside on in custom mode keeps them too, which
-- tools/test_server_priority_custom.lua covers
local function sent_resets(w, from)
  local aff, def = 0, 0
  for i = from, #w.sent do
    local cmd = (w.sent[i]:lower():gsub("%s+$", ""))
    if cmd == "curing priority reset" then aff = aff + 1 end
    if cmd == "curing priority defence list reset" then def = def + 1 end
  end
  return aff, def
end

do
  local w = world.new({ class = "Magi" })
  local from = #w.sent + 1
  w.svo.classchange("Druid")
  settle(w)
  local aff, def = sent_resets(w, from)
  check("serverside off: the defence list is reset", def > 0, tostring(def))
  check("serverside off: the affliction priorities are not reset", aff == 0, tostring(aff))
end

do
  local w = magi_on_serverside()
  local from = #w.sent + 1
  w.svo.classchange("Druid")
  settle(w)
  local aff, def = sent_resets(w, from)
  check("serverside on: the defence list is reset", def > 0, tostring(def))
  check("serverside on: the affliction priorities are reset", aff > 0, tostring(aff))
end

if #failures == 0 then
  print(("ALL PASS (%d checks)"):format(checks))
else
  for _, f in ipairs(failures) do print("FAIL: " .. f) end
  print(("%d of %d checks failed"):format(#failures, checks))
  os.exit(1)
end
