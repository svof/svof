--[[
The people tracker's map labels: each has a finite size and is temporary, so
it isn't saved with the map. A zoom of 0 made the size infinite, as Mudlet
divides by it. Taking labels off the map leaves the ones other people made:
the mapper script submits a permanent label's deletion to the crowdmap.

Runs the real Peopletracker_code.lua in a stub Mudlet, with createMapLabel's
arguments read by position and the lowest free label id reused, as Mudlet does.

  lua tools/test_peopletracker.lua
]]

local PATH = "src/scripts/svo (peopletracker)/svo People Tracker/Peopletracker_code.lua"

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

unpack = unpack or table.unpack

-- maps is area = {label id = text}
local created, maps, errors, handlers, options = {}, { [7] = {}, [8] = {} }, {}, {}, {}

local function signal(name)
  return {
    connect = function(_, f) handlers[name] = handlers[name] or {} table.insert(handlers[name], f) end,
    disconnect = function(_, f)
      for i = #(handlers[name] or {}), 1, -1 do
        if handlers[name][i] == f then table.remove(handlers[name], i) end
      end
    end,
  }
end
local function fire(name) for _, f in ipairs(handlers[name] or {}) do f() end end

svo = {
  sys = {}, me = {}, sk = {}, loader = {},
  conf = { labelsfont = 12, labelcolor = "white", clearlabels = true },
  config = { setoption = function(name, option) options[name] = option end },
  echof = function() end, getDefaultColor = function() return "" end,
  signals = setmetatable({}, { __index = function(t, k) t[k] = signal(k) return t[k] end }),
}
color_table = { white = { 255, 255, 255 }, black = { 0, 0, 0 } }

-- Alice is in a room with a unique name, Bob and Cara in one of two alike
local rooms = { [1] = { 5, 6, 0 }, [2] = { 1, 2, 0 }, [3] = { 3, 2, 0 } }
mmp = {
  currentroom = 1,
  pdb = { Alice = "Unique", Bob = "Alike", Cara = "Alike" },
  pdb_lastupdate = { Alice = true, Bob = true, Cara = true },
  roomexists = function() return true end,
  getnums = function(name) return name == "Unique" and { 1 } or { 2, 3 } end,
}
-- a deleted room has neither
local area_of = { [1] = 8, [2] = 7, [3] = 7 }
function getRoomArea(id) return area_of[id] end
function getRoomCoordinates(id) return unpack(rooms[id] or {}, 1, 3) end
-- puts a label on the area under its lowest free id
local function add(text, area)
  local map, id = maps[area or 7], 0
  while map[id] do id = id + 1 end
  map[id] = text
  return id
end
function createMapLabel(...)
  created[#created + 1] = { ... }
  local area, text = ...
  assert(area, "createMapLabel: bad argument #1 type (areaID as number expected, got nil!)")
  return add(text, area)
end
function deleteMapLabel(area, id) maps[area][id] = nil end
function getMapLabels(area)
  local t = {}
  for id, text in pairs(maps[area] or {}) do t[id] = text end
  return t
end
local function on_map()
  local t = {}
  for _, map in pairs(maps) do
    for _, text in pairs(map) do t[#t + 1] = text end
  end
  table.sort(t)
  return table.concat(t, " ")
end
function echoLink(_, code) errors[#errors + 1] = code end

assert(loadfile(PATH))()
svo.loader.peopletracker()
svo.sys.update_people_labels()

eq(errors[1], nil, "no error drawing")
eq(#created, 3, "labels drawn")

local texts = {}
for _, l in ipairs(created) do
  local text = l[2]
  texts[text] = l[3] .. "," .. l[4] .. "," .. l[5]
  eq(l[1], text == "(Alice)" and 8 or 7, text .. " area")
  eq(type(l[12]) == "number" and l[12] > 0, true, text .. " zoom above 0")
  eq(l[13], 12, text .. " font size")
  eq(l[14], true, text .. " on top")
  eq(l[15], true, text .. " not scaled")
  eq(l[16], "", text .. " font")
  eq(l[17], 255, text .. " text opacity")
  eq(l[18], 50, text .. " background opacity")
  eq(l[19], true, text .. " temporary")
end
eq(texts["(Alice)"], "5,6,0", "unique room")
eq(texts["(a)"], "1,2,0", "left alike room")
eq(texts["(a Bob, Cara)"], "3,2,0", "right alike room")

-- the next update takes the old labels off first
local ours = "(Alice) (a Bob, Cara) (a)"
svo.sys.update_people_labels()
eq(on_map(), ours, "redrawn once")

-- a change of area takes them off too, and frees their ids for a mapper's label
fire("newarea")
eq(on_map(), "", "cleared on a new area")
add("Shop")
add("Shop", 8)
svo.sys.update_people_labels()
eq(on_map(), ours .. " Shop Shop", "a mapper's label under a reused id stays")

-- a map loaded over the labels: its own have the ids ours had
maps = { [7] = {}, [8] = {} }
for i = 1, 5 do add("(Real" .. i .. ")") end
svo.sys.update_people_labels()
svo.sys.clean_old_labels()
eq(on_map(), "(Real1) (Real2) (Real3) (Real4) (Real5)", "a newly loaded map keeps its labels")

-- leaving takes them off
for _, name in ipairs({ "sysexitevent", "quit" }) do
  maps = { [7] = {}, [8] = {} }
  svo.sys.update_people_labels()
  fire(name)
  eq(on_map(), "", "cleared on " .. name)
end

-- a class change makes new signals and runs the loader again
svo.sys.update_people_labels()
handlers = {}
svo.loader.peopletracker()
eq(on_map(), "", "cleared on a class change")

-- labels in () that svof didn't draw stay
svo.sys.update_people_labels()
add("(Closed)")
add("(Zed)", 8)
fire("newarea")
eq(on_map(), "(Closed) (Zed)", "labels in () that aren't ours")

-- clearlabels off leaves ours on a change of area, also from the next load on
maps = { [7] = {}, [8] = {} }
options.clearlabels.ondisabled()
svo.sys.update_people_labels()
fire("newarea")
eq(on_map(), ours, "clearlabels turned off")
options.clearlabels.onenabled()
fire("newarea")
eq(on_map(), "", "clearlabels turned on")
handlers = {}
svo.conf.clearlabels = false
svo.loader.peopletracker()
svo.sys.update_people_labels()
fire("newarea")
eq(on_map(), ours, "loaded with clearlabels off")

-- a group past the last letter gets its number, and everyone is still drawn
maps = { [7] = {}, [8] = {} }
mmp.pdb, mmp.pdb_lastupdate = {}, {}
for i = 1, 28 do
  mmp.pdb["P" .. i] = "Alike" .. i
  mmp.pdb_lastupdate["P" .. i] = true
end
svo.sys.update_people_labels()
local groups, people = {}, 0
for _, text in pairs(maps[7]) do
  local group, person = text:match("^%((%w+) ?(%w*)%)$")
  groups[group] = (groups[group] or 0) + 1
  if person ~= "" then people = people + 1 end
end
eq(people, 28, "people drawn past the last letter")
for _, group in ipairs({ "a", "z", "27", "28" }) do eq(groups[group], 2, "rooms marked " .. group) end

-- rooms alike in two areas: each area gets the names, in its right-most room on each level
local function label_at(area)
  local t = {}
  for _, l in ipairs(created) do
    if l[1] == area then t[#t + 1] = l[2] .. "@" .. l[3] .. "," .. l[5] end
  end
  table.sort(t)
  return table.concat(t, " ")
end
local function draw_alike(ids)
  maps, created = { [7] = {}, [8] = {} }, {}
  mmp.pdb, mmp.pdb_lastupdate = { Bob = "Alike" }, { Bob = true }
  mmp.getnums = function() return ids end
  svo.sys.update_people_labels()
end
-- in the second area the right-most room has the lower id
rooms[4], rooms[5], rooms[6] = { 2, 9, 0 }, { 1, 9, 0 }, { 0, 9, 1 }
area_of[4], area_of[5], area_of[6] = 8, 8, 8
for _, ids in ipairs({ { 4, 3, 5, 2, 6 }, { 6, 2, 5, 3, 4 } }) do
  draw_alike(ids)
  eq(label_at(7), "(a Bob)@3,0 (a)@1,0", "names in the first area")
  eq(label_at(8), "(a Bob)@0,1 (a Bob)@2,0 (a)@1,0", "names in the second area, on both levels")
end

-- the mapper's search is cached, so it can list rooms deleted since
draw_alike({ 99, 2, 3 })
eq(on_map(), "(a Bob) (a)", "a deleted room is left out")
draw_alike({ 98, 99 })
eq(on_map(), "", "only deleted rooms")
eq(errors[1], nil, "no error at the end")

if #failures > 0 then
  print(#failures .. " of " .. checks .. " checks failed:")
  for _, f in ipairs(failures) do print("  " .. f) end
  os.exit(1)
end
print("all " .. checks .. " people tracker checks passed")
