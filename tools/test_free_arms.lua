--[[
Test of whether svof knows it has a free arm once restoration works on one.

sys.canoutr says whether there's an arm free to outrift and to raise a defence
with. Restoration turns a mutilated arm into a mangled one, and a mangled one
into a crippled one, and each still leaves the arm unusable. Removing the worse
affliction worked sys.canoutr out again, but adding the lesser one didn't, so svof
took an arm as free that wasn't.

For each state of the other arm, and each way the wait for restoration can end,
this checks that sys.canoutr is what svof works out from the afflictions it
has then.

It runs svof's real loaders through tools/svof_world.lua.

Run: lua tools/test_free_arms.lua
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

local svo = world.new({ class = "Infernal" }).svo
local LESSER = { mutilated = "mangled", mangled = "crippled" }
for worse, lesser in pairs(LESSER) do
  for arm, other in pairs({ leftarm = "rightarm", rightarm = "leftarm" }) do
    for _, state in ipairs({ "crippled", "mangled", "mutilated", false }) do
      for _, ending in ipairs({ "oncompleted", "ontimeout" }) do
        svo.reset.affs()
        if state then svo.addaffdict(svo.dict[state .. other]) end
        svo.addaffdict(svo.dict[worse .. arm])
        svo.signals.canoutr:emit()
        svo.dict["curing" .. worse .. arm].waitingfor[ending]()

        local label = string.format("%s%s, the other arm %s, %s", worse, arm, state or "fine", ending)
        eq(svo.affs[worse .. arm] == nil and svo.affs[lesser .. arm] ~= nil, true, label .. ": it's now " .. lesser)
        eq(svo.sys.canoutr, not state, label .. ": whether an arm is free")
      end
    end
  end
end

print(string.format("%d checks, %d failures", checks, #failures))
for i, f in ipairs(failures) do if i <= 40 then print("FAIL: " .. f) end end
if #failures > 0 then os.exit(1) end
print("ALL PASS")
