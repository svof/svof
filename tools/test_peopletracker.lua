--[[
The people tracker's map labels: each has a finite size and is temporary, so
it isn't saved with the map. A zoom of 0 made the size infinite, as Mudlet
divides by it.

Runs the real Peopletracker_code.lua in a stub Mudlet, with createMapLabel's
arguments read by position as Mudlet does.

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

local created, deleted, errors = {}, {}, {}

local function signal() return { connect = function() end, disconnect = function() end } end
svo = {
  sys = {}, me = {}, sk = {}, loader = {},
  conf = { labelsfont = 12, labelcolor = "white", clearlabels = false },
  config = { setoption = function() end },
  signals = setmetatable({}, { __index = function(t, k) t[k] = signal() return t[k] end }),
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
function getRoomArea() return 7 end
function getRoomCoordinates(id) return unpack(rooms[id]) end
function deleteMapLabel(area, id) deleted[#deleted + 1] = area .. ":" .. id end
function createMapLabel(...)
  created[#created + 1] = { ... }
  return #created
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
svo.sys.update_people_labels()
table.sort(deleted)
eq(table.concat(deleted, " "), "7:1 7:2 7:3", "old labels deleted")

if #failures > 0 then
  print(#failures .. " of " .. checks .. " checks failed:")
  for _, f in ipairs(failures) do print("  " .. f) end
  os.exit(1)
end
print("all " .. checks .. " people tracker checks passed")
