--[[
What losing an affliction does to the unknown ones, the ? on the prompt.

A ? stands for an affliction svof knows it has but can't name, so one comes
off only when svof loses an affliction it didn't know of. Losing a known one
leaves every ? on. svof got this wrong in three ways:

1. Losing one of 21 afflictions, mostly the ones focus cures, always took an
   unknown mental one off, known or not. Gaining agoraphobia did as well.
2. A passive cure's line counts your afflictions, and at the prompt takes a ?
   off if there are as many as before, as whatever was cured must have been
   unknown. GMCP's Remove comes before that line, so an affliction svof knew of
   was already out of the count, and looked like an unknown one. For one svof
   didn't know of, GMCP's handler had taken an unknownany off already, and a
   second went.
3. A focus cure's line always took an unknown mental one off. And a focus sent for
   a ? ignored that line, and was taken for one that cured nothing, which took
   every unknown mental one off.

It also checks that a focus's cure line that comes too soon after the command, as
an illusion's would, changes nothing.

This runs svof's real subsystems (tools/svof_world.lua). It proves nothing
about the game's own lines, or the triggers that call these functions.

Run: lua tools/test_unknown_accounting.lua
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, 0
local function eq(got, want, what)
  checks = checks + 1
  if got ~= want then
    failures = failures + 1
    print(("FAIL: %s: got %s, wanted %s"):format(what, tostring(got), tostring(want)))
  end
end

-- svof holding two ?s of one kind, with GMCP live or never heard from
local function holding(kind, live)
  local w = world.new({})
  local svo = w.svo
  if live then
    w.env.gmcp.Char.Afflictions = { List = {} }
    svo.signals.gmcpcharafflictionslist:emit()
  end
  svo.valid["simple" .. kind](2)
  w.prompt()

  function w.unknowns() return svo.affs[kind] and svo.dict[kind].count or 0 end
  function w.gain(aff)
    if live then
      w.env.gmcp.Char.Afflictions.Add = { name = svo.dict.svotossa[aff] }
      svo.signals.gmcpcharafflictionsadd:emit()
    else
      svo.addaffdict(svo.dict[aff])
    end
  end
  function w.removed_by_gmcp(aff)
    if not live then return end
    w.env.gmcp.Char.Afflictions.Remove = { svo.dict.svotossa[aff] }
    svo.signals.gmcpcharafflictionsremove:emit()
  end
  return w, svo
end

local KINDS = { "unknownmental", "unknownany" }
-- with a focus block, with the gone that took a ? off, and neither
local AFFS = { "confusion", "dementia", "agoraphobia", "guilt", "weakness", "fulminated", "clumsiness" }

for _, kind in ipairs(KINDS) do
  for _, live in ipairs({ false, true }) do
    for _, aff in ipairs(AFFS) do
      local case = ("%s, %s, %s"):format(kind, live and "GMCP" or "text only", aff)

      -- a passive cure, of one svof knows of and then of one it doesn't
      for _, known in ipairs({ true, false }) do
        local w, svo = holding(kind, live)
        if known then
          w.gain(aff)
          w.prompt()
          eq(svo.affs[aff] ~= nil, true, case .. ": svof has it")
        end
        eq(w.unknowns(), 2, case .. ": two ?s are held")
        w.removed_by_gmcp(aff)
        svo.valid.passive_cure()
        svo.valid.generic(aff)
        w.prompt()
        eq(svo.affs[aff], nil, case .. ": a passive cure takes it off")
        eq(w.unknowns(), known and 2 or 1,
          case .. (known and ": known, so both ?s stay" or ": unknown, so one ? comes off"))

        -- and nothing of that cure is left for the next one, which is silent
        svo.valid.passive_cure()
        w.prompt()
        eq(w.unknowns(), known and 1 or 0, case .. ": a later cure that names nothing takes one ? off")
      end

      -- svof told to take one off by name: it knew of it
      for _, remove in ipairs({ "removeaff", "vrmaff" }) do
        local w, svo = holding(kind, live)
        svo.gmcp_set_aside(svo.addaffdict, svo.dict[aff])
        svo[remove](aff)
        eq(svo.affs[aff], nil, case .. ": svo." .. remove .. " takes it off")
        eq(w.unknowns(), 2, case .. ": and leaves both ?s")
      end

      local w, svo = holding(kind, live)
      svo.dict[aff].aff.oncompleted()
      eq(w.unknowns(), 2, case .. ": gaining it leaves both ?s")
    end
  end
end

-- a focus, of an affliction svof knows of, one it doesn't, and nothing
for _, live in ipairs({ false, true }) do
  for _, aff in ipairs({ "stupidity", "peace", "stuttering" }) do
    -- sent for the affliction itself, or for the ?
    for _, sent in ipairs({ aff, "unknownmental" }) do for _, outcome in ipairs({ "known", "unknown", "nothing" }) do
      local w, svo = holding("unknownmental", live)
      local case = ("focus for %s, %s, %s, %s"):format(sent, live and "GMCP" or "text only", aff, outcome)
      w.env.getStopWatchTime = function() return 1 end -- long enough after the command to be real
      svo.conf.serverside = false
      if outcome ~= "unknown" then
        w.gain(aff)
        w.prompt()
      end
      for _, entry in pairs(svo.dict) do
        if type(entry) == "table" and type(entry.focus) == "table" then svo.killaction(entry.focus) end
      end
      svo.doaction(svo.dict[sent].focus)
      if outcome == "nothing" then
        svo.actions[sent .. "_focus"].completed("empty")
        eq(w.unknowns(), 0, case .. ": so no ? is mental")
      else
        w.removed_by_gmcp(aff)
        -- as the Focus trigger calls them: focus2 comes last, and takes a focus
        -- no line answered for one that cured nothing
        svo.valid.focus1()
        svo.valid["focus_cured_" .. aff]()
        svo.valid.focus2()
        w.prompt()
        eq(svo.affs[aff], nil, case .. ": it's gone")
        eq(svo.bals.focus, false, case .. ": and focus balance is used")
        eq(w.unknowns(), outcome == "known" and 2 or 1,
          case .. (outcome == "known" and ": both ?s stay" or ": one ? comes off"))
        eq(svo.actions[sent .. "_focus"], nil, case .. ": and svof isn't waiting on it any more")
      end
    end end
  end
end

-- a cure line too soon after the command to be real, whatever the focus was sent for
for _, sent in ipairs({ "stupidity", "unknownmental", "confusion" }) do
  local w, svo = holding("unknownmental", false)
  local case = "a fake cure of stupidity, focus sent for " .. sent
  w.gain("stupidity")
  w.gain("confusion")
  w.prompt()
  svo.conf.aillusion, svo.conf.serverside = true, false
  for _, entry in pairs(svo.dict) do
    if type(entry) == "table" and type(entry.focus) == "table" then svo.killaction(entry.focus) end
  end
  svo.doaction(svo.dict[sent].focus)
  w.env.getStopWatchTime = function() return 0 end
  svo.valid.focus1()
  svo.valid.focus_cured_stupidity()
  svo.valid.focus2()
  w.prompt()
  eq(svo.affs.stupidity ~= nil, true, case .. ": it stays")
  eq(w.unknowns(), 2, case .. ": both ?s stay")
  eq(svo.bals.focus, true, case .. ": and focus balance isn't used")
end

-- with serverside on or anti-illusion off, svof doesn't time a focus, even one it sent,
-- and takes the line
for case, set in pairs({
  ["with serverside on"] = { aillusion = true, serverside = true },
  ["with anti-illusion off"] = { aillusion = false, serverside = false },
}) do
  local w, svo = holding("unknownmental", false)
  w.gain("stupidity")
  w.prompt()
  svo.conf.aillusion, svo.conf.serverside = set.aillusion, set.serverside
  svo.killaction(svo.dict.stupidity.focus)
  svo.doaction(svo.dict.stupidity.focus)
  w.env.getStopWatchTime = function() return 0 end
  svo.valid.focus1()
  svo.valid.focus_cured_stupidity()
  svo.valid.focus2()
  w.prompt()
  eq(svo.affs.stupidity, nil, case .. ", a focus cure that comes at once is real")
end

-- a fake cure line and the real one in the same paragraph, both late enough to be
-- real. The fake one leaves an action svof hasn't sent, which has no stopwatch, and
-- Mudlet's getStopWatchTime wants one
for _, sent in ipairs({ "stupidity", "unknownmental" }) do
  local w, svo = holding("unknownmental", false)
  local case = "a fake cure of confusion with stupidity's, focus sent for " .. sent
  w.gain("stupidity")
  w.gain("confusion")
  w.prompt()
  svo.conf.aillusion, svo.conf.serverside = true, false
  for _, entry in pairs(svo.dict) do
    if type(entry) == "table" and type(entry.focus) == "table" then svo.killaction(entry.focus) end
  end
  local watches = 0
  w.env.createStopWatch = function() watches = watches + 1 return watches end
  w.env.getStopWatchTime = function(id)
    assert(type(id) == "number", "getStopWatchTime: no stopwatch")
    return 1
  end
  svo.doaction(svo.dict[sent].focus)
  svo.valid.focus1()
  svo.valid.focus_cured_confusion()
  local ok, why = pcall(svo.valid.focus_cured_stupidity)
  eq(ok, true, case .. ": no error: " .. tostring(why))
  svo.valid.focus2()
  w.prompt()
  eq(svo.affs.stupidity, nil, case .. ": the real one comes off")
end

-- one cure taking off an affliction svof knows of and one it doesn't, GMCP's
-- two Removes in either order, and on either side of the cure's line
for _, kind in ipairs(KINDS) do
  for _, order in ipairs({ { "clumsiness", "confusion" }, { "confusion", "clumsiness" } }) do
    for before = 0, 2 do
      local w, svo = holding(kind, true)
      w.gain("clumsiness")
      w.prompt()
      for i = 1, before do w.removed_by_gmcp(order[i]) end
      svo.valid.passive_cure()
      for i = before + 1, 2 do w.removed_by_gmcp(order[i]) end
      w.prompt()
      local case = ("%s, %s then %s, %d before the line"):format(kind, order[1], order[2], before)
      eq(svo.affs.clumsiness, nil, case .. ": the known one goes")
      eq(w.unknowns(), 1, case .. ": and one ? for the unknown one")
    end
  end
end

-- a level off a counted affliction, which GMCP sends as a Remove of the old
-- level and an Add of the new one
for _, kind in ipairs(KINDS) do
  local w, svo = holding(kind, true)
  local A = w.env.gmcp.Char.Afflictions
  A.Add = { name = "torntendons (2)" }
  svo.signals.gmcpcharafflictionsadd:emit()
  w.prompt()
  eq(svo.dict.torntendons.count, 2, kind .. ": torntendons is at level 2")
  A.Remove = { "torntendons (2)" }
  svo.signals.gmcpcharafflictionsremove:emit()
  A.Add = { name = "torntendons (1)" }
  svo.signals.gmcpcharafflictionsadd:emit()
  svo.valid.passive_cure()
  w.prompt()
  eq(svo.affs.torntendons and svo.dict.torntendons.count, 1, kind .. ": a passive cure takes a level off")
  eq(w.unknowns(), 2, kind .. ": and leaves both ?s, as svof knew of it")
end

do -- a general reset drops the prompt queue, so it clears the record itself
  local w, svo = holding("unknownmental", true)
  w.gain("confusion")
  w.prompt()
  w.removed_by_gmcp("confusion")
  eq(svo.sk.gmcp_accounted.confusion, true, "GMCP's cure of a known affliction is on record")
  svo.reset.general()
  eq(next(svo.sk.gmcp_accounted), nil, "and a general reset clears it")
end

print(("%d checks, %d failures"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
