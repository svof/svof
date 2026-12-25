--[[
Test of a salve that shows no cure line.

When svof applies a salve and the paragraph has no line it knows, svo.valid.apply2
runs the salve block's empty. The application still took salve balance, so svof
has to be off it, or it applies again at once. Many entries left it on, and some
had no empty, so svof showed the player an error link.

For every salve svof applies, in every class, it applies the salve, shows no cure
line, and checks that no error link comes up, that the action is over, and that
salve balance is gone. Mass is the exception: its entry says that a salve cure can
get misdiagnosed on a death, from an earlier application, so it keeps balance.

It runs svof's real loaders through tools/svof_world.lua.

Run: lua tools/test_empty_salves.lua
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

local classes = {}
for class in pairs(world.new({ class = "Infernal" }).svo.knownskills) do classes[#classes + 1] = class end
table.sort(classes)
eq(#classes > 20, true, "every class is read")

for _, class in ipairs(classes) do
  local w = world.new({ class = class })
  local svo = w.svo
  local errors = 0
  local echoLink = w.env.echoLink
  w.env.echoLink = function(text, ...)
    if text == "(e!)" then errors = errors + 1 end
    return echoLink(text, ...)
  end

  local names = {}
  for name, entry in pairs(svo.dict) do
    if type(entry) == "table" and entry.salve then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  -- an exact count on purpose: a salve added or lost shows up here
  eq(#names, 43, class .. ": every salve is read")

  for _, name in ipairs(names) do
    local label = class .. ": " .. name
    local entry = svo.dict[name]
    svo.bals.salve = true
    errors = 0
    if entry.aff then svo.addaffdict(entry) end
    svo.doaction(entry.salve)
    svo.valid.apply1()
    svo.valid.apply2()
    svo.lifevision.validate()
    eq(errors, 0, label .. ": an empty application shows no error")
    eq(svo.actions[name .. "_salve"], nil, label .. ": and ends the application")
    eq(svo.bals.salve, name == "mass", label .. ": and salve balance")
    if entry.aff then svo.rmaff(name) end
    if svo.actions["curing" .. name .. "_waitingfor"] then
      svo.killaction(svo.dict["curing" .. name].waitingfor)
    end
  end
end

print(string.format("%d checks, %d failures", checks, #failures))
for i, f in ipairs(failures) do if i <= 40 then print("FAIL: " .. f) end end
if #failures > 0 then os.exit(1) end
print("ALL PASS")
