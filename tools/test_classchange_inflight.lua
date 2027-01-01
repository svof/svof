--[[
Logic-level test of a class change while an action only the old class has is
in flight: sent, and not answered or timed out yet.

A class change loads the new class's dictionary and keeps svo.actions, the
list of what is in flight. Four places took actions from that list and
looked them up again in svo.dict by name, which gives nil for an action the
new class doesn't have, and for a custom defence until systemstart has
registered it again. In aeon and retardation one of them, sk.checkaeony, runs
as Curing_skeleton loads, so the error stopped the class change halfway and
svo.systemloaded stayed false, also after a new login. At normal speed the
class change worked, and the others failed if they ran before the action
timed out: svo.reset.general (a death), svo.cancel_sent_actions (stun and
sleep) and svo.valid.generic (a cure line svof can't link to what it sent).
They use the action on the list now.

This runs svof's required loaders through tools/svof_world.lua, which stubs
Mudlet. It proves what svof does, not what the game sends on a class change.

Run: lua tools/test_classchange_inflight.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function check(desc, ok, detail)
  checks = checks + 1
  if not ok then failures[#failures + 1] = desc .. (detail and (": " .. detail) or "") end
end

local function in_flight(svo, act)
  return svo.actions[act.name] ~= nil
end

local function holds_balance(svo, act)
  local using = svo.bals_in_use[act.balance]
  return (using and using[act.name]) ~= nil
end

local function check_held(what, svo, act)
  check(what .. ": " .. act.name .. " is in flight", in_flight(svo, act))
  check(what .. ": " .. act.name .. " holds its balance", holds_balance(svo, act))
end

-- runs f, which has to raise nothing and take act out of svof's two lists of
-- what's in flight, svo.actions and svo.bals_in_use
local function check_clears(what, svo, act, f, ...)
  local ok, err = pcall(f, ...)
  check(what .. " raises nothing", ok, tostring(err))
  check(what .. ": " .. act.name .. " is no longer in flight", not in_flight(svo, act))
  check(what .. ": " .. act.name .. " no longer holds its balance", not holds_balance(svo, act))
end

-- ===== in slow curing: svof keeps running =====

-- "Dragon" isn't a class svof knows, so it loads the one without skills
local CHANGES = {
  { from = "Monk", to = "Magi", entry = "fitness", balance = "physical" },
  { from = "Monk", to = "Dragon", entry = "fitness", balance = "physical" },
  { from = "Magi", to = "Monk", entry = "stoneskin", balance = "physical" },
  { from = "Runewarden", to = "Magi", entry = "rage", balance = "misc" },
}

for _, slow in ipairs({ "aeon", "retardation" }) do
  for _, c in ipairs(CHANGES) do
    local label = ("%s to %s in %s"):format(c.from, c.to, slow)
    local svo = world.new({ class = c.from, paused = false }).svo
    svo.addaffdict(svo.dict[slow])
    svo.sk.checkaeony()
    local act = svo.dict[c.entry][c.balance]
    svo.doaction(act)
    check_held(label .. ", before it", svo, act)

    check_clears(label .. ": the class change", svo, act, svo.classchange, c.to)
    check(label .. ": the new class doesn't have " .. c.entry, svo.dict[c.entry] == nil)
    check(label .. ": svof is running", svo.systemloaded == true, tostring(svo.systemloaded))
    check(label .. ": still in slow curing", svo.sys.sync == true)
  end
end

-- a custom defence every class has: its entry is made again at systemstart,
-- after sk.checkaeony has run
do
  local label = "a custom defence in aeon"
  local svo = world.new({ class = "Monk", paused = false }).svo
  svo.defences.custom = { warded = { class = "all", command = "ward self", on = "A ward settles about you." } }
  svo.classchange("Magi")
  svo.addaffdict(svo.dict.aeon)
  svo.sk.checkaeony()
  local act = svo.dict.warded.physical
  svo.doaction(act)
  check_held(label .. ", before it", svo, act)
  check_clears(label .. ": the class change", svo, act, svo.classchange, "Monk")
  check(label .. ": svof is running", svo.systemloaded == true, tostring(svo.systemloaded))
  check(label .. ": the new class has it too", svo.dict.warded ~= nil)
end

-- ===== at normal speed: what runs before the old action times out =====

local function changed_with(entry, balance)
  local svo = world.new({ class = "Runewarden", paused = false }).svo
  local act = svo.dict[entry][balance]
  svo.doaction(act)
  svo.classchange("Magi")
  check_held("normal speed, after the change", svo, act)
  return svo, act
end

do
  local svo, act = changed_with("fitness", "physical")
  check_clears("a death after the change", svo, act, svo.reset.general)
end

do
  local svo, act = changed_with("fitness", "physical")
  check_clears("a stun after the change", svo, act, svo.cancel_sent_actions)
end

-- fear and rage are both on the misc balance, so the line that says fear is
-- gone is taken for what rage did
do
  local svo, act = changed_with("rage", "misc")
  svo.addaffdict(svo.dict.fear)
  check_clears("a cure line after the change", svo, act, svo.valid.generic, "fear")
  check("a cure line after the change is filed", svo.lifevision.l.fear_misc ~= nil)
end

if #failures == 0 then
  print(("ALL PASS (%d checks)"):format(checks))
else
  for _, f in ipairs(failures) do print("FAIL: " .. f) end
  print(("%d of %d checks failed"):format(#failures, checks))
  os.exit(1)
end
