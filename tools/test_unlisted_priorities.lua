--[[
Test of the priorities svof gives what default_prios doesn't list.

dict_setup puts each of those below everything that has a place: defences at
the bottom, then cures, each by name. Slow curing has one list for every
balance. dict_setup used to leave them in the order the dictionary's table was
walked, so adding or removing any entry could swap two others, such as a Druid's
fitness and rest.

In every class, this loads default_prios and checks the order of the unlisted
ones, in each balance and in slow curing, and that they fill the places from 1 up
with none left out, except the one slow curing leaves for lovers.map. It also
checks that more entries in the dictionary don't swap any.

It runs svof's real loaders through tools/svof_world.lua.

Run: lua tools/test_unlisted_priorities.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s:\n  expected %s\n  got      %s", label, tostring(expected), tostring(actual))
  end
end

-- what default_prios lists: balance -> set of names, and slowcuring's "<name>_<balance>"
local listed = {}
do
  local balance
  for line in io.lines("src/resources/default_prios") do
    balance = line:match("^(%w+) = {") or balance
    local name = line:match('^%s+.-"([%w_]+)"')
    if name then
      listed[balance] = listed[balance] or {}
      listed[balance][name] = true
    end
  end
end
assert(listed.physical and listed.physical.diag and listed.slowcuring, "default_prios isn't read")

-- every action of a balance that field numbers, lowest first
local function ranked(svo, field)
  local out = {}
  for name, entry in pairs(svo.dict) do
    for balance, block in pairs(entry) do
      if type(block) == "table" and type(block[field]) == "number" then
        out[#out + 1] = { name = name, balance = balance, at = block[field], def = block.def and 0 or 1 }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.name .. a.balance < b.name .. b.balance
  end)
  return out
end

-- the order dict_setup should leave them in
local function by_rule(list)
  local out = {}
  for i, action in ipairs(list) do out[i] = action end
  table.sort(out, function(a, b)
    if a.def ~= b.def then return a.def < b.def end
    if a.name ~= b.name then return a.name < b.name end
    return a.balance < b.balance
  end)
  return out
end

local function names(list)
  local out = {}
  for i, action in ipairs(list) do out[i] = action.name .. "_" .. action.balance end
  return table.concat(out, " ")
end

local function check(svo, label)
  local orders = {}
  local balances = {}
  for _, action in ipairs(ranked(svo, "aspriority")) do
    balances[action.balance] = balances[action.balance] or {}
    table.insert(balances[action.balance], action)
  end
  balances["slow curing"] = ranked(svo, "spriority")
  for balance, list in pairs(balances) do
    local unlisted, below = {}, true
    local seen_listed, shared = false, nil
    for i, action in ipairs(list) do
      if action.at == 0 or list[i - 1] and list[i - 1].at == action.at then shared = action.name end
      local known
      if balance == "slow curing" then
        known = listed.slowcuring[action.name .. "_" .. action.balance]
      else
        known = listed[balance] and listed[balance][action.name]
      end
      if known then seen_listed = true
      else
        unlisted[#unlisted + 1] = action
        if seen_listed then below = action.name end
      end
    end
    eq(below, true, label .. ", " .. balance .. ": the unlisted are below the listed")
    eq(names(unlisted), names(by_rule(unlisted)), label .. ", " .. balance .. ": their order")
    eq(shared, nil, label .. ", " .. balance .. ": each has a place to itself")
    if #unlisted > 0 then
      -- slow curing leaves one empty, for the list of names in lovers.map
      local last = #unlisted + (balance == "slow curing" and 1 or 0)
      eq(unlisted[1].at .. " to " .. unlisted[#unlisted].at, "1 to " .. last,
        label .. ", " .. balance .. ": they fill the bottom places")
    end
    orders[balance] = names(unlisted)
  end
  return orders
end

-- more entries, as a later version might have. They have no balance that takes a place,
-- so all they change is the order the dictionary's table is walked in
local function more(name, source)
  if name ~= "dict" then return end
  local added = {}
  for i = 1, 40 do added[i] = string.format("    testmore%d = { waitingfor = { customwait = 1 } },\n", i) end
  local changed, n = source:gsub("\n    sstosvoa = {", function(anchor)
    return "\n" .. table.concat(added) .. anchor
  end, 1)
  assert(n == 1, "sstosvoa isn't in the dictionary to add entries before")
  return changed
end

local count = 0
for lower in pairs(world.new({ class = "Infernal" }).svo.knownskills) do
  count = count + 1
  -- as the game spells it, which some of the class's defences need
  local class = lower:gsub("%f[%a]%l", string.upper)
  local orders = check(world.new({ class = class, priorities = true }).svo, class)
  local again = check(world.new({ class = class, priorities = true, patch = more }).svo, class .. " with more entries")
  for balance, order in pairs(orders) do eq(again[balance], order, class .. ", " .. balance .. ": with more entries") end
end
eq(count >= 26, true, "every class is checked, " .. count)

for _, class in ipairs({ "Druid", "Sentinel" }) do
  local dict = world.new({ class = class, priorities = true }).svo.dict
  eq(dict.fitness.physical.aspriority > dict.rest.physical.aspriority, true, class .. ": fitness comes before rest")
end

print(string.format("%d checks, %d failures", checks, #failures))
for i, f in ipairs(failures) do if i <= 12 then print("FAIL: " .. f:sub(1, 900)) end end
if #failures > 0 then os.exit(1) end
print("ALL PASS")
