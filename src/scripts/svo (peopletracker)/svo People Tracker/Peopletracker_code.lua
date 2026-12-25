-- Svof (c) 2011-2018 by Vadim Peretokin

-- Svof is licensed under a
-- Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International License.

-- You should have received a copy of the license along with this
-- work. If not, see <http://creativecommons.org/licenses/by-nc-sa/4.0/>.


--[[
things to optimize: only do label updates on prompt
handling multiple rooms ideas:
 * draw a far-away label saying "also in area at '%s': blah, blah"
   -> can't work yet, because calculating a possible location would be a pain
 * put names in every room
   -> looks ugly in this combination: http://img7.imagebanana.com/img/oshg8lw5/Selection_037.png
 * label by single letters for groups, with only the rightmost room having the full list of names with letter) prepended
]]


svo.loader.peopletracker = function()

local sys, signals = svo.sys, svo.signals
local conf, sk = svo.conf, svo.sk

svo.me.watchfor = svo.me.watchfor or {}

svo.config.setoption("watchfor", {
  type = "string",
  check = function(what)
    if what:find("^%w+$") then return true end
  end,
  onset = function ()
    local name = string.title(svo.conf.watchfor)
    -- we want nil, not false so 'or' doesn't help
    if svo.me.watchfor[name] then svo.me.watchfor[name] = nil else svo.me.watchfor[name] = true end

    if svo.me.watchfor[name] then
      svo.echof("Added <0,255,0>%s%s to the watchfor list - use qwhow to see them.", name, svo.getDefaultColor())
    else
	svo.echof("Removed %s from the watchfor list.", name)
    end
    raiseEvent("svo watchfor name changed", name)
  end
})

-- a class change or reinstall runs this again: take off what the last run drew
if sys.clean_old_labels then sys.clean_old_labels() end

-- area = {label id = text}
local labels = {}

-- default to numerals when we run out
-- while defining this as a function would be nicer, it's easier for most people to mod if it's in this format
local multiplegroups = {'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z'}

conf.peopletracker = type(conf.peopletracker) == 'nil' and true or conf.peopletracker
svo.config.setoption('peopletracker', {
  type = 'boolean',
  onenabled = function ()
    if not deleteMapLabel or not createMapLabel then
      svo.echof("I'm sorry, but your Mudlet is too old and can't make labels on the map yet - update it!")
      conf.peopletracker = false
      raiseEvent("svo config changed", 'peopletracker')
      return
    end

    svo.echof("People tracker <0,250,0>enabled%s.", svo.getDefaultColor())
  end,
  ondisabled = function () sys.clean_old_labels() svo.echof("People tracker <250,0,0>disabled%s.", svo.getDefaultColor()) end,
  installstart = function () conf.peopletracker = true end,
})

conf.clearlabels = type(conf.clearlabels) == 'nil' and true or conf.clearlabels
svo.config.setoption('clearlabels', {
  type = 'boolean',
  onenabled = function () signals.newarea:connect(sys.clear_labels) svo.echof("<0,250,0>Will%s automatically clear old people tracker labels off the map.", svo.getDefaultColor()) end,
  ondisabled = function ()signals.newarea:disconnect(sys.clear_labels) svo.echof("<250,0,0>Won't%s automatically clear old people tracker labels off the map.", svo.getDefaultColor()) end,
  installstart = function () conf.clearlabels = true end,
})

conf.labelsfont = type(conf.labelsfont) == 'nil' and 10 or conf.labelsfont
svo.config.setoption('labelsfont', {
  type = 'number',
  onset = function () sys.update_people_labels() svo.echof("Labels set to draw at %dpt.", conf.labelsfont) end,
  installstart = function () conf.labelsfont = 10 end,
})

conf.labelcolor = conf.labelcolor or 'white'
conf.maxdupes = conf.maxdupes or 20
svo.config.setoption('labelcolor', {
  type = 'string',
  vconfig2string = true,
  check = function (what)
    if color_table[what] then return true end
  end,
  onshow = function (defaultcolour)
    fg('gold')
    echoLink("ppl: ", "", "svo People Tracker", true)
    fg(defaultcolour) echo("People tracker ")
    fg('a_cyan') echoLink((conf.peopletracker and 'on' or 'off'), "svo.config.set('peopletracker', "..(conf.peopletracker and 'false' or 'true')..", true)", "Click to "..(conf.peopletracker and 'disable' or 'enable').." people tracking on the map", true)
    fg(defaultcolour) echo("; using")
    fg(conf.labelcolor or 'a_cyan') echoLink(" "..(conf.labelcolor or '?'), "printCmdLine'vconfig labelcolor '", "Click to change the color", true)
    fg(defaultcolour) echo(" map labels (")
    fg('a_cyan') echoLink("view all", "showColors()", "Click to view possible color names that you can use for customizing the label colors", true)
    fg(defaultcolour)
    echo("); font size is ")
    fg('a_cyan') echoLink(tostring(conf.labelsfont), "printCmdLine'vconfig labelsfont '", "Click to set the font size for peopletracker labels", true)
    echo(".\n")
  end,
  onset = function ()
    local r,g,b = unpack(color_table[conf.labelcolor])
    sys.update_people_labels()
    svo.echof("Okay, will color the map labels in <%s,%s,%s>%s%s now.", r,g,b, conf.labelcolor, svo.getDefaultColor())
  end,
  installstart = function ()
    conf.labelcolor = 'blue'
  end
})

-- check for old Mudlet versions
if not deleteMapLabel or not createMapLabel then
  svo.echof("I'm sorry, but your Mudlet is too old and can't make labels on the map yet - update it!")
  return
end

sys.clean_old_labels = function()
  for areanum, arealabels in pairs(labels) do
    local current = getMapLabels(areanum)
    for label, text in pairs(arealabels) do
      -- Mudlet reuses the ids of deleted labels, so this one can be someone else's by now
      if type(current) == 'table' and current[label] == text then
        deleteMapLabel(areanum, label)
      end
    end
  end
  labels = {}
end
signals.sysexitevent:connect(sys.clean_old_labels, 'clean up map labels on quit')

-- whether a label in () looks like one that an older svof left in the saved map
local function is_leftover_label(areaid, labelid)
  local label = getMapLabel(areaid, labelid)
  if type(label) ~= 'table' then return false end
  -- Mudlet before 4.17 has no temporary labels: ours can be saved, and look like a mapper's
  if label.Temporary == nil then return true end

  local bg = label.BgColor
  if label.Temporary or label.Scaling or not label.OnTop or not bg or bg.r + bg.g + bg.b > 0 then return false end

  -- drawn with a zoom of 0, their height is infinite, or once Mudlet repairs it, in pixels
  -- instead of rooms: 15 or so. The mapper script's labels are 2 to 3 rooms high
  return not (label.Height > 0 and label.Height < 8)
end

sys.clear_labels = function()
  if not mmp then return end
  sys.clean_old_labels()

  local function clearlabels(areaid)
    local t = getMapLabels(areaid)
    if type(t) ~= 'table' then return end

    local starts, ends = string.starts, string.ends
    for labelid, text in pairs(t) do
      if starts(text, '(') and ends(text, ')') and is_leftover_label(areaid, labelid) then
        deleteMapLabel(areaid, labelid)
      end
    end
  end

  for areaid in pairs(mmp.areatabler or {}) do
    clearlabels(areaid)
  end
end

if conf.clearlabels then
  signals.newarea:connect(sys.clear_labels)
end

sys.update_people_labels = function ()
  -- drawwatch = drawwatch or createStopWatch()
  -- startStopWatch(drawwatch)

  local s,m = pcall(function()
    if not mmp then return end
    -- build a 'location = people' reverse map
    local r = {}
    -- keeps track at which index of multiplegroups are we at
    local multiplescount = 1

    local fr,fg,fb = unpack(color_table[conf.labelcolor or 'white'])
    local br,bg,bb = unpack(color_table.black)

    for k,v in pairs(mmp.pdb) do
      if mmp.pdb_lastupdate[k] then
        r[v] = r[v] or {}; r[v][#r[v]+1] = k
      end
    end

    sys.clean_old_labels()
    if not conf.peopletracker or not mmp.pdb_lastupdate or not mmp.roomexists(mmp.currentroom) then return end

    local getRoomArea, createMapLabel, getRoomCoordinates, concat, sort = getRoomArea, createMapLabel, getRoomCoordinates, table.concat, table.sort

    -- zoom (30) must not be 0: Mudlet divides the label's size by it
    local function createPeopleLabel(area, text, x, y, z)
      local id = createMapLabel(area, text, x, y, z, fr, fg, fb, br, bg, bb,
        30, conf.labelsfont, true, true, "", 255, 50, true) -- temporary overlay
      labels[area] = labels[area] or {}
      labels[area][id] = text
    end

    -- if we have a unique location, draw fancy labels in all rooms on 60% opacity
    for room, persons in pairs(r) do
      sort(persons)
      local ids = mmp.getnums(room, true)

      -- multiples? special case then. Current method implemented is #3
      if ids and #ids >1 and #ids <= conf.maxdupes then
        -- make a table of roomid = {x,y,z}
        -- in a separate variable, track the right-most room ID and x coordinate per-Z level
        local coords, rightmost = {}, {}
        for _, exactroomid in pairs(ids) do
          coords[exactroomid] = {getRoomCoordinates(exactroomid)}
          coords[exactroomid][4] = getRoomArea(exactroomid)

          if not rightmost[coords[exactroomid][3]] or
            coords[exactroomid][1] >= rightmost[coords[exactroomid][3]][1] then -- >= so rightmostroom is set at least once

            rightmost[coords[exactroomid][3]] =
              {coords[exactroomid][1], exactroomid} -- we don't account for the Y coordinate if the X's are the same atm, though
          end
        end

        -- now, draw!
        for roomid, l in pairs(coords) do
          local area = l[4]

          if rightmost[l[3]] and roomid == rightmost[l[3]][2] then
            -- doesn't account for multiplescount overflowing atm
            createPeopleLabel(area, '('..multiplegroups[multiplescount].." "..concat(persons, ", ")..')', l[1],l[2],l[3])
          else
            createPeopleLabel(area, '('..multiplegroups[multiplescount]..')', l[1],l[2],l[3])
          end
        end
        multiplescount = multiplescount +1

      elseif ids and #ids == 1 then
        local x,y,z = getRoomCoordinates(ids[1])
        local area = getRoomArea(ids[1])

        if area then -- somehow area can still be returned as nil
          createPeopleLabel(area, '('..concat(persons, ", ")..')', x,y,z)
        end
      end
    end
  end)

  if not s then
    echoLink("(e!)", [[echo([=[The problem was: ]]..m..[[]=])]], 'Oy - there was a problem with the peopletracker. Click on this link and submit a bug report with what it says.')
  end

  -- svo.echof("update took %s", stopStopWatch(drawwatch))
end

signals["mmapper updated pdb"]:connect(function()
  if isPrompt() then
    sys.update_people_labels()
  else
    sk.onprompt_beforeaction_add('update_labels', sys.update_people_labels)
  end
end, 'redraw labels')

signals.quit:connect(sys.clean_old_labels, 'clean up old labels on quit')

end
if svo.systemloaded then svo.loader.peopletracker() end