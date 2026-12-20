--[[
Regression test for the aff handlers of the counted afflictions in
`src/scripts/svo (actions dictionary)/Dictionary_of_actions_(affs-defs-misc).lua`.

The handlers run as svof's real loaders build them (tools/svof_world.lua):
aff_defaults gives each of these entries the same one. The gain functions
further down are extracted from the real source by anchor text and run in a
stub environment, and the test fails loudly if the anchors move.

What it covers: GMCP reports a counted affliction at level 1 when it is
gained, and the GMCP Add handler copies that level into the count. The gain
line gives no level, and DIAGNOSE's level of one svof didn't have reached
aff.oncompleted and was ignored, so a counted affliction only text reported
(blackout, or GMCP off) used to keep a count of 0, which the @affs prompt tag
showed as pressure(0). Each handler now raises the count to the level it's
given, or to 1 without one, once the affliction is recorded.

Seven things it pins:

  * each of the 15 handlers records its affliction at count 1 from 0, and
    publishes that once.
  * given a level, as DIAGNOSE gives one, it records that level.
  * a higher level GMCP already set is kept, with or without a level given.
  * an add GMCP refused, which records nothing, leaves the count at 0.
  * the fracture gain functions pass no level of their own: a hit's line
    can't say the level, and they used to pass 1 for each hit in a paragraph.
  * every entry in the file with a count field either has the floor or is
    listed in OWN_AMOUNT with the reason it sets its own count, so a new
    counted affliction can't be added without deciding.
  * svo.rmaff leaves no level behind, so a GMCP List resync that drops one
    and a later gain by text in blackout starts it at 1, not the old level.

A control strips the floor from the dictionary's source and expects the count
to stay at 0, so the checks above can't pass without the floor doing the work.

It proves nothing about Mudlet integration or real combat.

Run: lua tools/test_counted_floor.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local SRC = "src/scripts/svo (actions dictionary)/Dictionary_of_actions_(affs-defs-misc).lua"

local FLOORED = {
  'skullfractures', 'crackedribs', 'wristfractures', 'torntendons',
  'pressure', 'horror', 'pyre', 'crescendo',
  'cholerichumour', 'melancholichumour', 'phlegmatichumour', 'sanguinehumour',
  'unweavingbody', 'unweavingmind', 'unweavingspirit',
}

-- Counted entries whose aff handler sets the count itself, so the floor
-- doesn't apply
local OWN_AMOUNT = {
  ablaze = "codepaste.add_burn sets it, at least 1",
  bleeding ="adds the amount it's given, or 200",
  paradox = "sets 5",
  unknownany = "adds from 1",
  unknownmental = "adds from 1",
  unknowncrippledlimb = "adds from 1",
  unknowncrippledarm = "adds from 1",
  unknowncrippledleg = "adds from 1",
  unknowncure = "adds from 1",
}

local function read_file(path)
  local f, err = io.open(path, "r")
  if not f then error("cannot open " .. path .. ": " .. tostring(err)) end
  local data = f:read("*a")
  f:close()
  -- a Windows checkout may have CRLF; the anchors are written with LF
  return (data:gsub("\r\n", "\n"))
end

local source = read_file(SRC)

local function load_in(block, chunkname, env)
  -- Mudlet runs Lua 5.1, where only loadstring() takes a source string and
  -- the environment is applied with setfenv. Branch on setfenv rather than on
  -- a version string so this runs under either.
  local chunk, err
  if setfenv then
    chunk, err = loadstring(block, chunkname)
    if chunk then setfenv(chunk, env) end
  else
    chunk, err = load(block, chunkname, "t", env)
  end
  if not chunk then error("could not load the extracted code: " .. tostring(err)) end
  return chunk()
end

local checks, failures = 0, 0
local function check(desc, got, want)
  checks = checks + 1
  if got ~= want then
    failures = failures + 1
    print(string.format("FAIL %s: got %s, want %s", desc, tostring(got), tostring(want)))
  end
end

local world = dofile("tools/svof_world.lua")

-- Runs name's handler from count start, in a world made by world.new. Returns
-- the count and how many times it was published
local function run(w, name, start, level)
  local svo = w.svo
  local entry, published = svo.dict[name], 0
  svo.rmaff(name)
  entry.count = start
  local updateaffcount = svo.updateaffcount
  svo.updateaffcount = function(which) published = published + 1 return updateaffcount(which) end
  local ok, err = pcall(entry.aff.oncompleted, level)
  svo.updateaffcount = updateaffcount
  if not ok then return "error: " .. tostring(err), published end
  return entry.count, published
end

local textonly, gmcp = world.new({}), world.new({})
gmcp.env.gmcp.Char.Afflictions = { List = {} } -- GMCP reports none, so it refuses each
gmcp.svo.signals.gmcpcharafflictionslist:emit()
for _, name in ipairs(FLOORED) do
  local count, published = run(textonly, name, 0)
  check(name .. " gained by text is recorded at count 1", count, 1)
  check(name .. " is tracked", textonly.svo.affs[name] ~= nil, true)
  check(name .. " publishes the count once", published, 1)
  check(name .. " keeps a level GMCP set", (run(textonly, name, 3)), 3)
  check(name .. " takes the level DIAGNOSE gives", (run(textonly, name, 0, 3)), 3)
  check(name .. " takes a level given as text", (run(textonly, name, 0, "2")), 2)
  check(name .. " keeps a higher level GMCP set", (run(textonly, name, 4, 2)), 4)
  check(name .. " refused stays at 0", (run(gmcp, name, 0)), 0)
  check(name .. " refused with a level stays at 0", (run(gmcp, name, 0, 3)), 0)
  check(name .. " refused isn't tracked", gmcp.svo.affs[name], nil)
end

-- The control: with the floor taken out the count stays at 0, so the checks
-- above depend on the floor.
local floors_removed
local unfloored = world.new({ patch = function(loader, text)
  if loader ~= "dict" then return end
  text, floors_removed = text:gsub("\n%s*if affs%[name%] and this%.count < level [^\n]*", "")
  return text
end })
check("the control found the floor to take out", floors_removed, 1)
check("control: pressure without the floor stays at 0", (run(unfloored, 'pressure', 0)), 0)
check("control: pressure without the floor ignores a level", (run(unfloored, 'pressure', 0, 3)), 0)

-- The fracture gain functions, from the real loop in Simple aff trigger
-- functions, run twice in one paragraph: each passes no level on.
local SIMPLE = "src/scripts/svo (trigger functions)/Simple_aff_trigger_functions.lua"
local simple = read_file(SIMPLE)
local ls = simple:find("for _, affname in ipairs({'skullfractures', 'crackedribs', 'wristfractures', 'torntendons'}) do", 1, true)
local le = ls and simple:find("\nend\n", ls, true)
if not le then error("the fracture gain loop not found in " .. SIMPLE .. "; update this test's anchors") end
local added = {}
local lifevision = {l = {}}
function lifevision.add(p, other, arg)
  added[#added + 1] = {p = p, arg = arg}
  lifevision.l[p.name] = {arg = arg}
end
local fenv = {
  ipairs = ipairs, tonumber = tonumber, valid = {}, lifevision = lifevision,
  actions = {}, svo = {assert = function(c, m) if not c then error(m) end end,
    checkaction = function() end, dict = {}},
}
for _, f in ipairs({'skullfractures', 'crackedribs', 'wristfractures', 'torntendons'}) do
  fenv.svo.dict[f] = {aff = {}}
  fenv.actions[f .. '_aff'] = {p = {name = f .. '_aff'}}
end
load_in("return function() " .. simple:sub(ls, le + #"\nend") .. " end", "fracture gain loop", fenv)()
fenv.valid.simpleskullfractures()
fenv.valid.simpleskullfractures()
check("two fracture hits are added twice", #added, 2)
check("the first hit passes no level", added[1] and added[1].arg, nil)
check("the second hit passes no level", added[2] and added[2].arg, nil)
fenv.valid.simplecrackedribs(3)
check("a level a script gives is passed on", added[3] and added[3].arg, 3)

-- The humour tempering lines, from the real svo.valid.got_humour: the
-- doubly tempered one passes 2, which is how many temperings the line saw,
-- not a level, so none is passed on.
local MAIN = "src/scripts/svo (trigger functions)/Main_trigger_functions.lua"
local main = read_file(MAIN)
local hs = main:find("function svo.valid.got_humour(which,count)", 1, true)
local he = hs and main:find("\nend\n", hs, true)
if not he then error("svo.valid.got_humour not found in " .. MAIN .. "; update this test's anchors") end
added = {}
local henv = {
  lifevision = lifevision, actions = {cholerichumour_aff = {p = {name = 'cholerichumour_aff'}}},
  svo = {valid = {}, dict = {cholerichumour = {aff = {}}},
    assert = function(c, m) if not c then error(m) end end, checkaction = function() end},
}
load_in("return function() " .. main:sub(hs, he + #"\nend") .. " end", "got_humour", henv)()
henv.svo.valid.got_humour('choleric')
henv.svo.valid.got_humour('choleric', 2)
check("a tempering line passes no level", added[1] and added[1].arg, nil)
check("a doubly tempered line passes no level", added[2] and added[2].arg, nil)

-- Every entry with a count field is floored or sets its own count.
local floored, seen = {}, {}
for _, name in ipairs(FLOORED) do floored[name] = true end
-- An entry starts with "<name> = {" alone on a line, indented four spaces, and
-- its count field is six in, though not always its first field
local current
for line in (source .. "\n"):gmatch("([^\n]*)\n") do
  local name = line:match("^    ([%w_]+) = {$")
  if name then current = name
  elseif line == "      count = 0," and current then seen[current] = true end
end
for name in pairs(seen) do
  if not floored[name] and not OWN_AMOUNT[name] then
    check(name .. " has a count but neither the floor nor its own amount", false, true)
  end
end
for _, name in ipairs(FLOORED) do check(name .. " is a counted entry", seen[name], true) end
for name in pairs(OWN_AMOUNT) do check(name .. " is a counted entry", seen[name], true) end

-- A removal leaves no level behind. The floor never lowers a count, so a
-- level an affliction had when it went, through a GMCP List resync or an
-- empty cure, which reset nothing, used to come back with the next gain by
-- text
do
  local w = world.new({ class = "Infernal" })
  local svo, env = w.svo, w.env
  local function list(names)
    local l = {}
    for i, n in ipairs(names) do l[i] = { name = n, desc = "" } end
    env.gmcp.Char.Afflictions.List = l
    svo.signals.gmcpcharafflictionslist:emit()
  end
  list({})
  env.gmcp.Char.Afflictions.Add = { name = "pressure (3)", desc = "" }
  svo.signals.gmcpcharafflictionsadd:emit()
  check("GMCP's Add sets pressure at 3", svo.dict.pressure.count, 3)
  list({}) -- its Remove was missed, and a resync drops it
  check("a List resync that drops pressure leaves no level", svo.dict.pressure.count, 0)
  svo.addaffdict(svo.dict.blackout) -- GMCP goes quiet, text decides
  svo.paragraph_length = 1
  svo.valid.simplepressure()
  w.prompt()
  check("so the gain line in blackout records it at 1", svo.dict.pressure.count, 1)
end
do -- GMCP off
  local w = world.new({ class = "Infernal" })
  local svo = w.svo
  svo.addaffdict(svo.dict.skullfractures)
  check("skullfractures is tracked", svo.affs.skullfractures ~= nil, true)
  svo.dict.skullfractures.count = 4
  svo.rmaff('skullfractures') -- as an empty cure removes, resetting nothing
  check("any removal leaves no level", svo.dict.skullfractures.count, 0)
end

-- The unknowncrippled stacks put one fewer back in onremoved, which reads the
-- count, so rmaff resetting it first wiped the whole stack on one mending
-- (review of #883)
for _, name in ipairs({ "unknowncrippledarm", "unknowncrippledleg", "unknowncrippledlimb" }) do
  local w = world.new({ class = "Infernal" })
  local svo = w.svo
  svo.dict[name].aff.oncompleted()
  svo.dict[name].aff.oncompleted()
  check(name .. ": two are tracked", svo.dict[name].count, 2)
  svo.dict[name].salve.oncompleted()
  check(name .. ": one mending leaves one", svo.dict[name].count, 1)
  check(name .. ": and it's still tracked", svo.affs[name] ~= nil, true)
  svo.dict[name].salve.oncompleted()
  check(name .. ": a second mending leaves none", svo.dict[name].count, 0)
  check(name .. ": and it's gone", svo.affs[name] ~= nil, false)
end

print(string.format("%d checks, %d failures", checks, failures))
if failures > 0 then print("FAILED") os.exit(1) end
print("ALL PASS")
