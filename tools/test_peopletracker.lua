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

local created, map, errors, handlers = {}, {}, {}, {}
local INF = 1 / 0

local function signal(name)
  return {
    connect = function(_, f) handlers[name] = handlers[name] or {} table.insert(handlers[name], f) end,
    disconnect = function() end,
  }
end
local function fire(name) for _, f in ipairs(handlers[name]) do f() end end

string.starts = function(s, with) return s:sub(1, #with) == with end
string.ends = function(s, with) return s:sub(-#with) == with end

svo = {
  sys = {}, me = {}, sk = {}, loader = {},
  conf = { labelsfont = 12, labelcolor = "white", clearlabels = true },
  config = { setoption = function() end },
  signals = setmetatable({}, { __index = function(t, k) t[k] = signal(k) return t[k] end }),
}
color_table = { white = { 255, 255, 255 }, black = { 0, 0, 0 } }

-- Alice is in a room with a unique name, Bob and Cara in one of two alike
local rooms = { [1] = { 5, 6, 0 }, [2] = { 1, 2, 0 }, [3] = { 3, 2, 0 } }
mmp = {
  areatabler = { [7] = "Area" },
  currentroom = 1,
  pdb = { Alice = "Unique", Bob = "Alike", Cara = "Alike" },
  pdb_lastupdate = { Alice = true, Bob = true, Cara = true },
  roomexists = function() return true end,
  getnums = function(name) return name == "Unique" and { 1 } or { 2, 3 } end,
}
function getRoomArea() return 7 end
function getRoomCoordinates(id) return unpack(rooms[id]) end
-- puts a label on area 7 under the lowest free id. props are getMapLabel's
local function add(text, props)
  local id = 0
  while map[id] do id = id + 1 end
  local label = { Text = text, Height = 0.6, Scaling = false, OnTop = true, Temporary = false, BgColor = { r = 0, g = 0, b = 0 } }
  for k, v in pairs(props or {}) do label[k] = v end
  map[id] = label
  return id
end
function createMapLabel(...)
  local l = { ... }
  created[#created + 1] = l
  return add(l[2], { Height = 18 / l[12], OnTop = l[14], Scaling = not l[15], Temporary = l[19] or false })
end
function deleteMapLabel(area, id) if area == 7 then map[id] = nil end end
function getMapLabels(area)
  local t = {}
  if area == 7 then for id, l in pairs(map) do t[id] = l.Text end end
  return t
end
function getMapLabel(area, id) return area == 7 and map[id] or nil end
local function on_map()
  local t = {}
  for _, l in pairs(map) do t[#t + 1] = l.Text end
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
  eq(l[1], 7, text .. " area")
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
svo.sys.update_people_labels()
eq(on_map(), ours .. " Shop", "a mapper's label under a reused id stays")

-- a map loaded over the labels: its own have the ids ours had
map = {}
for i = 1, 5 do add("Real" .. i) end
svo.sys.update_people_labels()
svo.sys.clean_old_labels()
eq(on_map(), "Real1 Real2 Real3 Real4 Real5", "a newly loaded map keeps its labels")

-- labels in (): what an older svof left in the saved map goes, a mapper's stays
local function after_sweep(props)
  map = {}
  add("(Closed)", props)
  fire("newarea")
  return on_map()
end
eq(after_sweep({ Height = INF }), "", "leftover, infinite")
eq(after_sweep({ Height = INF - INF }), "", "leftover, not a number")
eq(after_sweep({ Height = -1 }), "", "leftover, size lost in a json map")
eq(after_sweep({ Height = 18 }), "", "leftover, size repaired to pixels")
eq(after_sweep(), "(Closed)", "a mapper's, looking just like ours")
eq(after_sweep({ Height = 18, Scaling = true }), "(Closed)", "a mapper's, large and scaled")
eq(after_sweep({ Height = 18, OnTop = false }), "(Closed)", "a mapper's, large and behind the rooms")
eq(after_sweep({ Height = 18, BgColor = { r = 255, g = 0, b = 0 } }), "(Closed)", "a mapper's, large and red")
eq(after_sweep({ Height = 18, Temporary = true }), "(Closed)", "another script's temporary label")

-- Mudlet before 4.17 says nothing of these, and any label in () goes as before
map = { [0] = { Text = "(Alice)", Height = 0.6, BgColor = { r = 0, g = 0, b = 0 } } }
fire("newarea")
eq(on_map(), "", "old Mudlet")
eq(errors[1], nil, "no error at the end")

if #failures > 0 then
  print(#failures .. " of " .. checks .. " checks failed:")
  for _, f in ipairs(failures) do print("  " .. f) end
  os.exit(1)
end
print("all " .. checks .. " people tracker checks passed")
