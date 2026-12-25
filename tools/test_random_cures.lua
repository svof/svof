--[[
What a random cure (tree, shrugging, panacea, dragonheal) and a focus can
cure, now that svo.dict_setup fills empty.treecurables and empty.focuscurables
from the entries: treecures = true on the entry, and a focus block that isn't
disabled.

It runs svof's real loaders through tools/svof_world.lua, for every class:

  * both lists, and the focus_cured_ handlers, are the hand-written ones they
    replace, name for name, sorted and with each name once
  * svo.treecurables and svo.focuscurables are the same tables, still so after
    dict_setup runs again, as a priority import does
  * an affliction a player defines joins the tree list unless no random cure
    takes it, keeps its place when dict_setup runs again, and leaves with it

  lua tools/test_random_cures.lua
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

-- the hand-written lists these replace, sorted, as they were on
-- in-client-svof at 6a3e0806
local TREE = ([[
  ablaze addiction aeon agoraphobia anorexia asthma blackout claustrophobia clumsiness confusion
  crackedribs crippledleftarm crippledleftleg crippledrightarm crippledrightleg crushedthroat
  darkshade dazed dazzled deadening dementia depression disloyalty dizziness earworm epilepsy fear flushings
  frozen fulminated generosity guilt haemophilia hallucinations healthleech hellsight
  hypersomnia hypochondria illness impatience indifference inlove itching justice lethargy
  loneliness manaleech masochism mycalium pacifism paralysis paranoia parasite peace
  phlogistication pyramides rebbies recklessness relapsing retribution sandfever selarnia
  sensitivity shadowmadness shivering shyness skullfractures slashedthroat slickness spiritburn
  stupidity stuttering tenderskin tension timeloop torntendons unknownany unknowncrippledarm
  unknowncrippledleg unknownmental unweavingspirit vertigo voyria weakness wristfractures]]):gsub("%s+", " "):gsub("^ ", "")
local FOCUS = ([[
  agoraphobia anorexia claustrophobia confusion dementia dizziness epilepsy hallucinations
  inlove loneliness masochism pacifism paranoia peace recklessness shyness stupidity stuttering
  unknownmental vertigo]]):gsub("%s+", " "):gsub("^ ", "")
-- the focus_cured_ handlers: fear's line is watched for though svof never
-- focuses for it, and unknownmental has no line
local HANDLERS = FOCUS:gsub("unknownmental ", ""):gsub("epilepsy ", "epilepsy fear ")

local function joined(t) return table.concat(t, " ") end

local function count(t, name)
  local n = 0
  for _, v in ipairs(t) do if v == name then n = n + 1 end end
  return n
end

local classes = {}
for class in pairs(world.new({ class = "Infernal" }).svo.knownskills) do classes[#classes + 1] = class end
table.sort(classes)
eq(#classes > 20, true, "every class is read")

for _, class in ipairs(classes) do
  local svo = world.new({ class = class }).svo
  eq(joined(svo.empty.treecurables), TREE, class .. ": what a tree can cure")
  eq(joined(svo.empty.focuscurables), FOCUS, class .. ": what a focus can cure")
  local handlers = {}
  for key in pairs(svo.valid) do
    local name = type(key) == "string" and key:match("^focus_cured_(.+)$")
    if name then handlers[#handlers + 1] = name end
  end
  table.sort(handlers)
  eq(joined(handlers), HANDLERS, class .. ": the focus cure handlers")
end

do -- dict_setup again: the same tables, no name twice
  local svo = world.new().svo
  local tree, focus = svo.treecurables, svo.focuscurables
  svo.dict_setup()
  eq(svo.empty.treecurables, tree, "svo.treecurables is still the tree list")
  eq(svo.empty.focuscurables, focus, "svo.focuscurables is still the focus list")
  eq(joined(tree), TREE, "and it lists each name once")
  eq(joined(focus), FOCUS, "and so does the focus list")
end

do -- afflictions a player defines
  local svo = world.new().svo
  local spec = { cures = "Eat Kelp / Eat Aurum", gain = { "You feel itchy all over." } }
  eq(svo.afflictions.register("itchy", spec), true, "one a random cure takes registers")
  eq(svo.afflictions.register("stuck", { cures = "Eat Kelp / Eat Aurum", gain = { "You feel stuck." }, norandomcure = true }),
    true, "and one none takes")
  eq(count(svo.treecurables, "itchy"), 1, "the first is on the tree list")
  eq(count(svo.treecurables, "stuck"), 0, "the second isn't")
  svo.dict_setup()
  eq(count(svo.treecurables, "itchy"), 1, "and it stays when dict_setup runs again")
  svo.afflictions.unregister("itchy")
  svo.afflictions.unregister("stuck")
  eq(joined(svo.treecurables), TREE, "and it leaves when it's taken out")
end

print(string.format("%d checks, %d failures", checks, #failures))
for _, f in ipairs(failures) do print("FAIL " .. f) end
if #failures > 0 then os.exit(1) end
print("ALL PASS")
