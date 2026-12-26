-- Svof (c) 2011-2018 by Vadim Peretokin

-- Svof is licensed under a
-- Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International License.

-- You should have received a copy of the license along with this
-- work. If not, see <http://creativecommons.org/licenses/by-nc-sa/4.0/>.

-- Integration with serverside curing - mirroring of Svof's priorities to
-- serverside in an efficient, seamless manner

svo = svo or {}; svo.loader = svo.loader or {}
svo.loader.serverside = function()

local sys, affs, defdefup, defkeepup, signals = svo.sys, svo.affs, svo.defdefup, svo.defkeepup, svo.signals
local conf, sk, me, defs = svo.conf, svo.sk, svo.me, svo.defs
local stats = svo.stats

-- update serverside prios in general
signals["svo prio changed"]:connect(function()
  if not conf.serverside then return end

  if not sk.priochangetimer then
    sk.priochangetimer = tempTimer(0, function() sk.updateserversideprios() end)
  end
end, 'update serverside prios on svo prio change')

-- update serverside prios with custom svo.dict overrides, ie for health which is not on serverside prios
signals["svo prio changed"]:connect(function(action, balance, newprio, slowcuring)
  if not (conf.serverside and svo.dict[action][balance].onprioswitch) then return end

  svo.dict[action][balance].onprioswitch(newprio, slowcuring)
end, 'run onprioswitch dict functions')

-- start out with blank prios, so a diff on switch to basic has the right stuff
signals["svo system loaded"]:connect(function()
  sk.priosbeforechange = sk.getblankbeforestateprios()
end, 'get initial state of prios')

function sk.resetserversideprios()
  if conf.serverside then
    -- clear both curingsets, not just the one in use, or the other keeps the
    -- old class's defences on keepup. Anything still queued was meant for the
    -- old class and is resent from scratch after this, so custom mode stops
    -- waiting for it first
    sk.serverprios_dropunsent()
    sk.affqueue, sk.defqueue, sk.affqueueslow, sk.defqueueslow = {}, {}, {}, {}
    sk.priolength = {affqueue = 0, affqueueslow = 0, defqueue = 0, defqueueslow = 0}
    sk.clearpriocommands()
    send("curingset switch "..sk.keptcuringset(), false)
    for _, queue in ipairs({"normal", "slow"}) do
      -- the affliction numbers are the player's own in custom mode
      if not sk.customserverprios() then sk.sendpriocommand("curing priority reset", queue) end
      sk.sendpriocommand("curing priority defence list reset", queue)
    end
  else
    -- the game keeps trying the old class's defences on its list, so that is
    -- reset. The affliction numbers don't have that problem, and with
    -- serverside off nothing sends them back, so they stay the player's own
    svo.sendcuringprio("list reset","defence")
  end

	sk.priochangecache = {
    special = {
      focustoggle = conf.focus
    }
	}
  sk.priosbeforechange = sk.getblankbeforestateprios()
end

-- after a class change has reloaded the system: the reset left both
-- curingsets on the game's defaults, so send the new class's priorities now
-- rather than at the next keepup or ignore change
function sk.resyncserversideprios()
  if not conf.serverside or svo.logging_in then return end

  sk.handleserversideswitch()
  -- the new class's dictionary can differ in what svof cures itself
  sk.serverprios_send()
  -- health and mana order, which the diff doesn't cover
  sk.serverspecials_send()
end

-- runs every onprioswitch in the dictionary: the special things the diff
-- doesn't cover, such as the health and mana order
function sk.serverspecials_send()
  for _, actiont in pairs(svo.dict) do
    for _, balancet in pairs(actiont) do
      if type(balancet) == 'table' and balancet.onprioswitch then
        balancet.onprioswitch()
      end
    end
  end
end

function sk.sendpriorityswitch(action, balance, raffs, rdefs, cache, slow)
  local isdefence, priority, gamename, istype
	
  if svo.dict[action][balance].def then
    isdefence = 'defence '
    istype = 'defence'
    priority = rdefs[action]
  elseif svo.dict[action].aff and svo.dict[action].noserverprio then
    -- the game has no priority for it, so its name would set another's
    svo.debugf("sk.sendpriorityswitch: %s has no serverside priority", action)
    return
  elseif svo.dict[action].aff and not svo.dict[action].aff.notagameaff then
    isdefence = ''
    istype = 'affliction'
    priority = raffs[action]
  else -- an action that's not an aff or a def - ignore
    svo.debugf("(e!) sk.sendpriorityswitch: quitting, %s (%s) is not an aff or a def", action, balance)
    return
  end

  -- in custom mode the affliction numbers are the player's, not a place in
  -- svof's lists
  if istype == 'affliction' and sk.customserverprios() then return end

  -- caps at 25, so pool everything after on 25
  if priority > 25 then priority = 25 end
  -- and a defence has the player's number for it in this mode, if any
  if istype == 'defence' and sk.customserverprios() then priority = sk.serverdefs_number(action) or priority end

  -- if already in cache at same priority, don't send
  if cache[action] == priority then
    svo.debugf("%s is already on %s, ignoring", action, cache[action])
    return
  else
    cache[action] = priority
  end

  gamename = svo.dict[action].gamename and svo.dict[action].gamename or action
  if istype == 'defence' then sk.serverdefs_sending(gamename, priority, slow) end
  svo.sendcuringprio(gamename .. " " .. priority, istype, slow)
end

function sk.sendpriorityignore(action, balance, rignoreaffs, rignoredefs, cache, slow)
  if svo.logging_in then return end
  local isdefence, priority, gamename, istype

  if svo.dict[action][balance].def then
    isdefence = "defence "
    istype = 'defence'
    priority = 'reset'
  elseif svo.dict[action].aff and svo.dict[action].noserverprio then
    -- the game has no priority for it, so its name would set another's
    svo.debugf("sk.sendpriorityignore: %s has no serverside priority", action)
    return
  elseif svo.dict[action].aff and not svo.dict[action].aff.notagameaff then
    isdefence = ""
    istype = 'affliction'
    priority = 26
  else -- an action that's not an aff or a def - ignore
    svo.debugf("(e!) sk.sendpriorityignore: quitting, %s (%s) is not an aff or a def", action, balance)
    return
  end

  -- custom mode sends its own 26s (sk.serverprios_refresh)
  if istype == 'affliction' and sk.customserverprios() then return end

  -- if already in cache at same priority, don't send
  if cache[action] == 'ignore' then
    svo.debugf("%s is already on %s, ignoring", action, cache[action])
    return
  else
    cache[action] = 'ignore'
  end

  gamename = svo.dict[action].gamename and svo.dict[action].gamename or action
  -- the game confirms a reset as 0
  if istype == 'defence' then sk.serverdefs_sending(gamename, 0, slow) end

  svo.sendcuringprio(gamename .. " " .. priority, istype, slow)
end

-- the balances a curingset syncs: the importables without slowcuring. The
-- slowcuring list also holds focus, happened and tempmap places, which
-- the game has no priority for, so they never enter a split
sk.syncbalances = {'herb', 'smoke', 'salve', 'sip', 'purgative', 'physical', 'moss', 'misc'}

-- the slowcuring list split by balance, narrowed to the sync balances
function sk.splitsyncbals(list)
  local balances, split = sk.splitbals(list), {}
  for _, balance in ipairs(sk.syncbalances) do
    if balances[balance] then split[balance] = balances[balance] end
  end
  return split
end

-- splits every balance of one curingset into afflictions, defences and
-- ignored ones, each a name - position table. An affliction has one
-- priority in the game however many balances svof cures it on, so one
-- with several - slickness, on herb and smoke - gets the position on the
-- balance its entry names in serverpriobalance. Without one, it gets the
-- least urgent of its positions on the sync balances, so it is never cured
-- ahead of something svof puts above it on any of them. No entry in svof's
-- dictionary relies on that; an affliction defined with vcustomaff and
-- cured on two balances does, and gets its least urgent place
function sk.splitserverprios(neworderbals)
  local split, levels, named, dict = {}, {}, {}, svo.dict

  for balance, neworder in pairs(neworderbals) do
    local affs, defs, ignoreaffs, ignoredefs = sk.splitdefs(balance, neworder)
    local r = {affs = {}, defs = {}, ignoreaffs = {}, ignoredefs = {}}
    for index, aff in pairs(affs) do
      r.affs[aff] = index
      if dict[aff].serverpriobalance == balance then
        named[aff] = index
      elseif not levels[aff] or index > levels[aff] then
        levels[aff] = index
      end
    end
    for index, def in pairs(defs) do r.defs[def] = index end
    for index, aff in pairs(ignoreaffs) do r.ignoreaffs[aff] = index end
    for index, def in pairs(ignoredefs) do r.ignoredefs[def] = index end
    split[balance] = r
  end

  for _, r in pairs(split) do
    for aff in pairs(r.affs) do r.affs[aff] = named[aff] or levels[aff] end
  end

  return split
end

-- an affliction has one priority in a curingset whatever its balances, so
-- its balances share one cache; a defence's cache is its balance's
local function serverpriocache(caches, balance, action)
  local key = svo.dict[action][balance].def and balance or 'affliction'
  caches[key] = caches[key] or {}
  return caches[key]
end

function sk.updateserversideprios()
--Don't do anything before we log in. Clear the timer on the way out, or
--nothing would ever start another sync
  if svo.logging_in then sk.priochangetimer = nil return end

  if not sk.priochangetimer then return end
  sk.updateserverwatch = sk.updateserverwatch or createStopWatch()
  startStopWatch(sk.updateserverwatch)

  -- don't notify of prio changes until the system is loaded, as they can get shuffled around a bit
  if not svo.systemloaded then sk.priochangetimer = nil return end
  local afterstate = sk.getafterstateprios()
  svo.debugf("sk.updateserverwatch sk.getafterstateprios: %s", getStopWatchTime(sk.updateserverwatch))

  local basictableindexdiff = svo.basictableindexdiff

  -- the normal curingset's balances are split together, so an affliction on
  -- two of them gets one number
  local neworderbals = {}
  for _, balance in ipairs(sk.syncbalances) do
    if sk.priosbeforechange[balance] then
      -- get the new list of prios, sorted in importance
      neworderbals[balance] = svo.prio.getsortedlist(balance)
    end
  end
  local split = sk.splitserverprios(neworderbals)

  for balance, data in pairs(sk.priosbeforechange) do
    if balance == 'slowcuring' then
      sk.priochangecache[balance] = sk.priochangecache[balance] or {}
      local priochangecache = sk.priochangecache[balance]

      -- make the diff of snapshots
      local diffslow = basictableindexdiff(data.data, afterstate[balance].newdata)
      -- split the slowcuring actions into separate balances
      local diff = sk.splitbals(diffslow)

      -- get the new list of prios, sorted in importance
      local neworderslow = svo.prio.getsortedlist(balance)
      -- split the action_balance actions into separate balances
      local splitslow = sk.splitserverprios(sk.splitsyncbals(neworderslow))

      -- if not in slowcuring mode, switch to slowcuring prios first
      for balance, r in pairs(splitslow) do
        if diff[balance] then
          -- update for the changes
          for _, action in pairs(diff[balance]) do
            local cache = serverpriocache(priochangecache, balance, action)
            -- check if this is something actually on prios. an aff could be ignored, a def not on keepup
            if r.affs[action] or r.defs[action] then
              sk.sendpriorityswitch(action, balance, r.affs, r.defs, cache, true)
            elseif r.ignoreaffs[action] or r.ignoredefs[action] then
              sk.sendpriorityignore(action, balance, r.ignoreaffs, r.ignoredefs, cache, true)
            end
          end
        end
      end
    else
      -- make the diff of snapshots
      local diff = basictableindexdiff(data.data, afterstate[balance].newdata)
      -- if next(diff) then svo.debugf("%s diff: %s", balance, pl.pretty.write(diff)) end
      local r = split[balance]

      -- update for the changes
      for _, action in pairs(diff) do
        local cache = serverpriocache(sk.priochangecache, balance, action)
        -- check if this is something actually on prios. an aff could be ignored, a def not on keepup
        if r.affs[action] or r.defs[action] then
          sk.sendpriorityswitch(action, balance, r.affs, r.defs, cache, false)
        elseif r.ignoreaffs[action] or r.ignoredefs[action] then
          sk.sendpriorityignore(action, balance, r.ignoreaffs, r.ignoredefs, cache, false)
        end
      end
    end
  end

  sk.priochangetimer = nil

  -- save new state for next change
  svo.debugf("sk.updateserverwatch sk.getbeforestateprios: %s", getStopWatchTime(sk.updateserverwatch))
  sk.priosbeforechange = sk.getbeforestateprios()

  svo.debugf("sk.updateserverwatch: %s", stopStopWatch(sk.updateserverwatch))
end

-- splits slowcuring prios by balance
function sk.splitbals(list)
  local balances, valid_sync_action = {}, svo.valid_sync_action

  for i = 1, #list do
    local action_balance = list[i]

    local _, action, balance = valid_sync_action(action_balance)
    balances[balance] = balances[balance] or {}
    local balancet = balances[balance]
    balancet[#balancet+1] = action
  end

  return balances
end

-- returns true if the given action should be ignored on serverside, which it should be if:
-- it's ignored in system in general
-- it's handled by Svof instead of serverside
-- it's not on keepup
-- if we're in defup and it's not on defup
-- its custom onservereignore function returns true
function sk.shouldignoreserverside(action)
  return (
    svo.ignore[action] or
    not svo.serverignore[action] or
    (not sys.deffing and defkeepup[defs.mode][action] == false) or
    (sys.deffing and defdefup[defs.mode][action] == false) or
    (svo.dict[action].onservereignore and svo.dict[action].onservereignore())
  ) -- false so afflictions are okay, which are a nil
end
svo.shouldignoreserverside = sk.shouldignoreserverside

function sk.handleserversideswitch()
  if not sk.priochangetimer then
    sk.priochangetimer = tempTimer(0, function() sk.updateserversideprios() end)
  end
end

function sk.handleserversideswitch_keepup(defmode, action)
  if not svo.dict[action] then return end

  -- don't do anything for the current defences mode
  if defmode ~= defs.mode then return end

  if not sk.priochangetimer then
    sk.priochangetimer = tempTimer(0, function() sk.updateserversideprios() end)
  end
end

-- splits defs up into another list and removes them from the affs one
-- also remove uncurable actions that aren't affs, and defs that
-- aren't on defup or keepup
function sk.splitdefs(balance, list)
  local defslist, disableddefs, disabledaffs, dict, defmode = {}, {}, {}, svo.dict, svo.defs.mode

  -- prune list to only be a list of affs, save defs and disable defs into another list
  -- iterate backwards, so we can remove items from the list safely
  for i = #list, 1, -1 do
    local action = list[i]

    -- take care of defs
    if dict[action][balance].def then
      -- check that it's not undeffable in-game and on keepup
      if not dict[action][balance].undeffable and 
			  ((sys.deffing and defdefup[defmode][action]) or 
				(not sys.deffing and defkeepup[defmode][action])) and not 
				sk.shouldignoreserverside(action) then
				
          defslist[i] = list[i]
          list[i] = nil
      -- if it's off keepup, send to another list so those defs get ignored
      elseif not dict[action][balance].undeffable and sk.shouldignoreserverside(action) then
        disableddefs[#disableddefs+1] = list[i]
        list[i] = nil
      else
        -- make sure to remove a def either way
        list[i] = nil
      end
    else
      -- remove if not priotisable
      if dict[action][balance].uncurable or dict[action][balance].irregular then
        list[i] = nil
      -- if handled by svo, or handled by serverside and on normal ignore, ignore
      elseif dict[action].aff and sk.shouldignoreserverside(action) then
        disabledaffs[#disabledaffs+1] = list[i]
        list[i] = nil
      end
    end
  end

  return list, defslist, disabledaffs, disableddefs
end


-- gets a snapshot of priorities, skipping actions that should be ignored
function sk.getbeforestateprios()
  local beforestate = {}
  local importables = {
    'herb',
    'smoke',
    'salve',
    'sip',
    'purgative',
    'physical',
    'moss',
    'misc',
    'slowcuring',
  }

  local make_prio_tablef = svo.make_prio_tablef

  for _, balance in ipairs(importables) do
    beforestate[balance] = {}

    if balance == 'slowcuring' then
      -- get the before state for diffing
      local data = svo.make_sync_prio_tablef("%s_%s", function(action)
        return not sk.shouldignoreserverside(action)
      end, { focus = true })
      beforestate[balance] = {data = data}
    else
      -- get the before state for diffing
      local data = make_prio_tablef(balance, function(action)
        return not sk.shouldignoreserverside(action)
      end)
      beforestate[balance] = {data = data}
    end
  end

  return beforestate
end

-- gets a blanked out state of before prios - useful if all of them need to be reset serverside
function sk.getblankbeforestateprios()
  local beforestate = {}
  local importables = {
    'herb',
    'smoke',
    'salve',
    'sip',
    'purgative',
    'physical',
    'moss',
    'misc',
    'slowcuring',
  }
  local make_prio_tablef = svo.make_prio_tablef

  for _, balance in ipairs(importables) do
    beforestate[balance] = {}

    if balance == 'slowcuring' then
      -- get the before state for diffing
      local data = svo.make_sync_prio_tablef("%s_%s", nil, { focus = true })
      -- set all prios to negative, so things get set or ignored serverside properly
      local nullify, c = {}, -1
      for _,v in pairs(data) do nullify[c] = v; c = c - 1 end
      beforestate[balance] = {data = nullify}
    else
      -- get the before state for diffing
      local data = make_prio_tablef(balance)
      -- set all prios to negative, so things get set or ignored serverside properly
      local nullify, c = {}, -1
      for _,v in pairs(data) do nullify[c] = v; c = c - 1 end
      beforestate[balance] = {data = nullify}
    end
  end

  return beforestate
end

function sk.getafterstateprios()
  local afterstate = {}
  local importables = {
    'herb',
    'smoke',
    'salve',
    'sip',
    'purgative',
    'physical',
    'moss',
    'misc',
    'slowcuring',
  }

  local make_prio_tablef = svo.make_prio_tablef

  for _, balance in ipairs(importables) do
    afterstate[balance] = {}

    if balance == 'slowcuring' then
      -- get the new state
      local newdata = svo.make_sync_prio_tablef("%s_%s", function(action)
        return not sk.shouldignoreserverside(action)
      end, { focus = true })
      -- create an action - prio table for retrieval of location using diffs
      local action_prio = {}
      for k,v in pairs(newdata) do action_prio[v] = k end
      afterstate[balance] = {newdata = newdata, action_prio = action_prio}
    else
      -- get the new state
      local newdata = make_prio_tablef(balance, function(action)
        return not sk.shouldignoreserverside(action)
      end)
      -- create an action - prio table for retrieval of location using diffs
      local action_prio = {}
      for k,v in pairs(newdata) do action_prio[v] = k end
      afterstate[balance] = {newdata = newdata, action_prio = action_prio}
    end
  end

  return afterstate
end

function sk.notifypriodiffs(beforestate, afterstate)
  local basictableindexdiff = svo.basictableindexdiff
	local raiseEvent = raiseEvent

  -- don't notify of prio changes until the system is loaded, as they can get shuffled around a bit
  if not svo.systemloaded then return end

  for balance, data in pairs(beforestate) do
    if balance == 'slowcuring' then
      -- make the diff of snapshots
      local diff = basictableindexdiff(data.data, afterstate[balance].newdata)
      local valid_sync_action = svo.valid_sync_action

      -- now only notify for the differences. An action taken out, such as
      -- a defence the player defined and deleted, is in the before state
      -- only, and there is nothing to change for it
      for _, a in pairs(diff) do
        -- not balance: the number is in slowcuring's snapshot, not the entry's own balance's
        local valid, action, syncbalance = valid_sync_action(a)
        if valid then
          raiseEvent("svo prio changed", action, syncbalance, afterstate[balance].action_prio[a], 'slowcuring')
        end
      end
    else
      -- make the diff of snapshots
      local diff = basictableindexdiff(data.data, afterstate[balance].newdata)

      -- notify only for the changes
      for _, a in pairs(diff) do
        if svo.dict[a] then
          raiseEvent("svo prio changed", a, balance, afterstate[balance].action_prio[a])
        end
      end
    end
  end
end


-- returns an alphabetically sorted, indexed list of all actions serverside can do
function sk.getallserversideactions()
  local type = type

  local actions = {}
  for action, balances in pairs(svo.dict) do
    for balance, data in pairs(balances) do
      if type(data) == 'table' and balance ~= 'waitingfor' and balance ~= 'aff' and balance ~= 'gone' and balance ~= 'happened' and not data.uncurable and not data.undeffable then
        actions[action] = true
      end
    end
  end

  local actionslist = {}
  for k,_ in pairs(actions) do
    actionslist[#actionslist+1] = k
  end

  table.sort(actionslist)

  return actionslist
end

--[[ reading the game's own affliction priorities ]]

-- What the game says its affliction priorities are, read from CURING PRIORITY
-- LIST and from the lines that answer a change. Only custom mode uses it
-- (vconfig serverprios custom, below).
--   sets       curingset name -> { [entry] = number }, with each entry named
--              as the list names it: 'paralysis', or 'unweavingmind(2)' for
--              exactly two stacks. Afflictions svof has no action for are
--              kept too. A set is here only once its whole list was read
--   active     the curingset in use, once the game has said which: in a
--              switch, or in a list's header
--   maxstacks  the game's affliction name -> the most stacks it said it has
--   list       the list being read, and reader, the trigger reading it
--   opening    the lists asked for to show them (serverlist_open), and
--              openback, a curingset of the player's own to give back after
--   told       what an opened list was told to differ on, by curingset, and
--              deftold, the same for the defences, after the login check too,
--              with the game's number for each, or false for none
sk.serverread = sk.serverread or {sets = {}, maxstacks = {}}
-- vconfig focus and insomnia changes that wait for a status (sk.serverstatus_want)
sk.serverread.held = sk.serverread.held or {}

-- the game can have more curingsets, such as DEFAULT: their lists are read,
-- but nothing in them is the player's numbers for svof's
local svofsets = {normal = true, slowcuring = true}

local serverlist_opening = "Your affliction curing priorities for the priority set "
local serverswitch_opening = "You will now cure using the "
local serverlist_header = "^" .. serverlist_opening .. "(%w+):$"
local serverlist_footer = "Affs with priority 26 are ignored."
-- a list is 26 levels and their wraps; past this, something else is being read
local serverlist_longest = 100

-- 'paralysis' gives paralysis, 'unweavingmind(2)' gives unweavingmind and 2,
-- and anything that isn't an entry gives nil
function sk.serverentry(entry)
  local name, stack = entry:match("^([%w_]+)%((%d+)%)$")
  if name then return name, tonumber(stack) end
  if entry:match("^[%w_]+$") then return entry end
end

local function serverlist_stop()
  local read = sk.serverread
  local list = read.list
  read.list = nil
  if read.reader then killTrigger(read.reader); read.reader = nil end
  if list and list.asked == 'open' and not list.whole then sk.serverlist_cutshort(list.set) end
end

-- files the open level's entries, false if one of them isn't an entry or was
-- already listed
local function serverlist_closelevel(list)
  if not list.level then return true end

  -- the game wraps a long level at the screen width, so the entries are
  -- split only after joining. A level with nothing on it gives an empty entry
  for listed in table.concat(list.text, " "):gmatch("[^,]+") do
    local entry = listed:match("^%s*(.-)%s*$")
    if entry ~= "" then
      if not sk.serverentry(entry) or list.entries[entry] then return false end
      list.entries[entry] = list.level
    end
  end

  list.level, list.text = nil, nil
  return true
end

-- every line after a list's header. The set is kept only when the footer
-- arrives with every line before it read, so a list that is cut short, or
-- that something else lands in, changes nothing
function sk.serverlist_line(text, isprompt)
  local read = sk.serverread
  local list = read.list
  if not list or isprompt then serverlist_stop() return end

  if text == "" then return end
  -- the reader can be handed the header that started it
  if not list.level and not next(list.entries) and text:match(serverlist_header) then return end

  list.lines = list.lines + 1
  if list.lines > serverlist_longest then serverlist_stop() return end

  if text == serverlist_footer then
    -- a list svof asked for is hidden, and the prompt after it
    if list.asked then svo.deleteLineP() end
    list.whole = serverlist_closelevel(list) and next(list.entries) and true or false
    if list.whole then read.sets[list.set] = list.entries end
    serverlist_stop()
    if list.whole then sk.serverlist_read(list.set, list.asked) end
    return
  end

  if list.asked then deleteLine() end

  local level, rest = text:match("^(%d+):%s*(.*)$")
  if level then
    level = tonumber(level)
    if not serverlist_closelevel(list) or level < 1 or level > 26 or list.levels[level] then
      serverlist_stop()
      return
    end
    list.level, list.text, list.levels[level] = level, {rest}, true
  elseif list.level then
    -- a wrapped level carries on without a number
    list.text[#list.text+1] = text
  else
    serverlist_stop()
  end
end

-- The game's defence list: the header, then a "name : number" line for each
-- defence on it, and no footer. It ends at the prompt or at the first line
-- that isn't one of its own, such as the answer to the next command.
-- read.defsets holds it by curingset
function sk.serverdeflist_stop()
  local read = sk.serverread
  read.deflist = nil
  if read.defreader then killTrigger(read.defreader); read.defreader = nil end
end

-- the answers to svof's own commands that can follow a defence list with no
-- prompt between
local function serverdeflist_followed(text)
  for _, opening in ipairs({serverswitch_opening, serverlist_opening, "Your defence priorities for curing set ",
    "You have set the '", "All your curing affliction priorities ", "Curing Status:"}) do
    if text:find(opening, 1, true) == 1 then return true end
  end
  return false
end

function sk.serverdeflist_line(text, isprompt)
  local read = sk.serverread
  local list = read.deflist
  if not list then sk.serverdeflist_stop() return end
  if text == "" and not isprompt then return end
  if not isprompt and not next(list.entries) and text:match("^Your defence priorities for curing set %w+:$") then return end

  local name, number = text:match("^([%w_]+)%s*:%s*(%d+)$")
  if name and not isprompt then
    list.lines = list.lines + 1
    if list.lines > serverlist_longest * 3 then sk.serverdeflist_stop() return end
    list.entries[name] = tonumber(number)
    if list.asked then deleteLine() end
    return
  end

  -- the list is over: what ends it isn't the list's, and stays. In a list
  -- svof asked for to show it, a line that isn't the answer to a command of
  -- svof's landed in the middle of it
  if list.asked == 'open' and not isprompt and not serverdeflist_followed(text) then
    sk.serverdeflist_stop()
    sk.serverlist_cutshort('defences')
    return
  end
  read.defsets = read.defsets or {}
  read.defsets[list.set] = list.entries
  sk.serverdeflist_stop()
  sk.serverdefs_read(list.set, list.asked)
  if list.asked then sk.serverprios_offerrestore() end
end

-- CURING STATUS: the header, a line of dashes, a "Label: value" line for each
-- setting with empty lines between the groups, and a closing line of dashes.
-- read.status holds the settings below by svof's name for each, and
-- read.statusother the rows svof has no name for, by the game's label and as
-- the game printed them. Both are kept only when the closing line arrives
-- with every line before it read, so a status that is cut short changes
-- nothing. The focus with and without guilt and fulminated switches aren't in
-- it
sk.serverstatus_rows = {
  ["Enabled"]                   = 'enabled',
  ["Reporting commands"]        = 'reporting',
  ["Sipping"]                   = 'sipping',
  ["Affliction Curing"]         = 'afflictions',
  ["Defence Upkeep"]            = 'defences',
  ["Curing Method"]             = 'method',
  ["Fallback Curing"]           = 'fallback',
  ["Custom Curing Priority"]    = 'custompriority',
  ["Custom Defence Priority"]   = 'customdefpriority',
  ["Health/Mana Priority"]      = 'healthmana',
  ["Sip health at"]             = 'siphealth',
  ["Sip mana at"]               = 'sipmana',
  ["Eat moss below health"]     = 'mosshealth',
  ["Eat moss below mana"]       = 'mossmana',
  ["Use focus"]                 = 'focus',
  ["Focus over herbs"]          = 'focusoverherbs',
  ["Use tree"]                  = 'tree',
  ["Use clot"]                  = 'clot',
  ["Clot at"]                   = 'clotat',
  ["Clot to"]                   = 'clotto',
  ["Use insomnia"]              = 'insomnia',
  ["Will cure fractures above"] = 'healthaffsabove',
  ["Will use mana above"]       = 'manathreshold',
  ["Will clot health until"]    = 'clothealth',
  ["Batch actions"]             = 'batch',
  ["Use Kaido Transmute"]       = 'kaidotransmute',
}

-- a status is 28 rows, its blank lines and its dashes; past this, something
-- else is being read
local serverstatus_longest = 60

-- Yes and No are true and false, "90%", "70% health" and "60 bleeding" are
-- their numbers, and anything else stays as the game printed it
local function serverstatus_value(text)
  if text == "Yes" then return true end
  if text == "No" then return false end
  local number = text:match("^(%d+)%%") or text:match("^(%d+) bleeding$")
  if number then return tonumber(number) end
  return text
end

function sk.serverstatus_stop()
  local read = sk.serverread
  read.statusreading = nil
  if read.statusreader then killTrigger(read.statusreader); read.statusreader = nil end
end

-- a status that stopped before its closing line changes no setting. One svof
-- asked for is asked for once more, and when that is cut short too, or the
-- player typed it themselves and nothing was asked, nothing more is sent here:
-- a toggle that needs the status asks later (sk.serverstatus_want)
function sk.serverstatus_cut(status)
  sk.serverstatus_stop()
  if not status.asked then return end
  local read = sk.serverread
  if read.statusretried then
    if read.statustimer then killTimer(read.statustimer); read.statustimer = nil end
    sk.serverstatus_warn()
    return
  end
  read.statusretried = true
  read.statusasked = true
  sk.serverstatus_arm()
  sendAll("curing status", false)
end

-- every line after a status's header
function sk.serverstatus_line(text, isprompt)
  local read = sk.serverread
  local status = read.statusreading
  if not status then sk.serverstatus_stop() return end
  if isprompt then sk.serverstatus_cut(status) return end

  -- the reader can be handed the header that started it, which the trigger
  -- has hidden already
  if not status.open and text == "Curing Status:" then return end
  -- a status svof asked for isn't shown
  if status.asked then deleteLine() end
  if text == "" then return end

  status.lines = status.lines + 1
  if status.lines > serverstatus_longest then sk.serverstatus_cut(status) return end

  if text:match("^%-+$") then
    if not status.open then status.open = true return end
    sk.serverstatus_stop()
    if next(status.known) then
      read.status, read.statusother = status.known, status.other
      if read.statustimer then killTimer(read.statustimer); read.statustimer = nil end
      sk.serversettings_taken()
    end
    return
  end

  local label, value = text:match("^(.-):%s+(.-)%s*$")
  if not status.open or not label or value == "" then sk.serverstatus_cut(status) return end

  local name = sk.serverstatus_rows[label]
  if name then
    status.known[name] = serverstatus_value(value)
  else
    status.other[label] = value
  end
end

-- ===== the game's curing settings in custom mode =====
--
-- In auto mode svof sends the game its own vconfig values and never reads the
-- game's. In custom mode every row of CURING STATUS is the player's: svof
-- sends none of them on its own, reads the status and CURING FOCUS at login,
-- on the switch to custom and when serverside goes on, and sets its own
-- options to match. A vconfig change still sends its one command, as the
-- player's own. Three rows don't move svof's side: Defence Upkeep, Sipping
-- and Affliction Curing. svof's own keepup, sipping and curing go on as they
-- are, and svof warns when the game's switch leaves something undone.

-- the game's reply to each setting command, as captured 2026-11-15
local serversetting_replies = {
  ["Curing activated."] = {'enabled', true},
  ["Curing disabled."] = {'enabled', false},
  ["Command reporting activated."] = {'reporting', true},
  ["Command reporting disabled."] = {'reporting', false},
  ["Automatic sipping of healing elixirs activated."] = {'sipping', true},
  ["Automatic sipping of healing elixirs disabled."] = {'sipping', false},
  ["Automatic affliction curing activated."] = {'afflictions', true},
  ["Automatic affliction curing disabled."] = {'afflictions', false},
  ["Automatic defence handling activated."] = {'defences', true},
  ["Automatic defence handling disabled."] = {'defences', false},
  ["You will now use transmutation cures."] = {'method', "Transmutation"},
  ["You will now use concoction-based cures."] = {'method', "Concoctions"},
  ["You will now use alternative curing methods if your selected curing type is not available."] = {'fallback', true},
  ["You will no longer use alternative curing methods if your selected curing type is not available."] = {'fallback', false},
  ["Curing will now prioritise health over mana."] = {'healthmana', "Health"},
  ["Curing will now prioritise mana over health."] = {'healthmana', "Mana"},
  ["Automatic usage of focusing activated."] = {'focus', true},
  ["Automatic usage of focusing disabled."] = {'focus', false},
  ["You will now prioritise focus over herbs."] = {'focusoverherbs', true},
  ["You will now prioritise herbs over focus."] = {'focusoverherbs', false},
  ["Automatic usage of the tree tattoo activated."] = {'tree', true},
  ["Automatic usage of the tree tattoo disabled."] = {'tree', false},
  ["You will now use the insomnia ability."] = {'insomnia', true},
  ["You will now not use the insomnia ability."] = {'insomnia', false},
  ["You will now attempt to clot your wounds."] = {'clot', true},
  ["You will no longer attempt to clot your wounds."] = {'clot', false},
  ["You will now attempt to cure multiple things at once."] = {'batch', true},
  ["You will now cure one thing at a time."] = {'batch', false},
  ["You will now use kaido transmute when you can."] = {'kaidotransmute', true},
  ["You will no longer use kaido transmute."] = {'kaidotransmute', false},
}

local serversetting_numbers = {
  {"^Health curing threshold set to (%d+)%%%.$", 'siphealth'},
  {"^Mana curing threshold set to (%d+)%%%.$", 'sipmana'},
  {"^Moss health curing threshold set to (%d+)%%%.$", 'mosshealth'},
  {"^Moss mana curing threshold set to (%d+)%%%.$", 'mossmana'},
  {"^Will clot above (%d+) bleeding%.$", 'clotat'},
  {"^Will clot down to (%d+) bleeding%.$", 'clotto'},
  {"^Will clot down to the default value of (%d+) bleeding%.$", 'clotto'},
  {"^You will now use mana if above (%d+)%% of your maximum mana reserves%.$", 'manathreshold'},
  {"^Will cure health based afflictions above (%d+)%%%.$", 'healthaffsabove'},
  {"^You will now use corrupted clotting if above (%d+)%% of your maximum health reserves%.$", 'clothealth'},
}

-- the setting a line of the game's is about and its value. The third result
-- is true for a line of CURING FOCUS, which shows settings and changes none.
-- CURING FOCUS has a line for a guilt or fulminated switch only while it is
-- off: sk.serverfocus_line takes a switch with no line for one that is on
local function serversetting_of(text)
  local known = serversetting_replies[text]
  if known then return known[1], known[2] end
  for _, reply in ipairs(serversetting_numbers) do
    local number = text:match(reply[1])
    if number then return reply[2], tonumber(number) end
  end

  local aff = text:match("^You will now focus while afflicted by (%a+)%.$")
  if aff then return 'focuswith'..aff, true end
  aff = text:match("^You will no longer focus while afflicted by (%a+)%.$")
  if aff then return 'focuswith'..aff, false end

  aff = text:match("^You will not focus while afflicted by (%a+)%.$")
  if aff then return 'focuswith'..aff, false, true end
  local state = text:match("^Automatic usage of focusing is currently (%a+)%.$")
  if state == 'enabled' or state == 'disabled' then return 'focus', state == 'enabled', true end
  if text == "You will prioritise herbs over focusing." then return 'focusoverherbs', false, true end
  if text == "You will prioritise focus over herbs." then return 'focusoverherbs', true, true end
end

-- the on and off switches, by the word and the status's name, which are the
-- same. CURING USECLOT is CURING CLOT too
local serversetting_switches = {reporting = true, sipping = true, afflictions = true, defences = true,
  fallback = true, clot = true, insomnia = true, batch = true, tree = true}
local serversetting_switchalias = {useclot = 'clot'}
local serversetting_amounts = {siphealth = 'siphealth', sipmana = 'sipmana', mosshealth = 'mosshealth',
  mossmana = 'mossmana', clotat = 'clotat', clotto = 'clotto', healthaffsabove = 'healthaffsabove',
  manathreshold = 'manathreshold', clothealth = 'clothealth'}

-- the setting a curing command changes, and the value it gives it: nil for
-- a value svof can't tell from the command
local function serversetting_ofcommand(command)
  local word, arg = command:lower():match("^curing (%S+)%s*(.-)%s*$")
  if not word then return end
  local switch
  if arg == 'on' then switch = true elseif arg == 'off' then switch = false end

  if arg == "" then
    if word == 'on' then return 'enabled', true end
    if word == 'off' then return 'enabled', false end
    return
  end
  if word == 'transmutation' then
    if switch == nil then return end
    return 'method', switch and "Transmutation" or "Concoctions"
  end
  if word == 'priority' then
    if arg == 'health' then return 'healthmana', "Health" end
    if arg == 'mana' then return 'healthmana', "Mana" end
    return
  end
  if word == 'focus' then
    if switch ~= nil then return 'focus', switch end
    if arg == 'first' then return 'focusoverherbs', true end
    if arg == 'second' then return 'focusoverherbs', false end
    local aff = arg:match("^without(%a+)$")
    if aff then return 'focuswith'..aff, false end
    aff = arg:match("^with(%a+)$")
    if aff then return 'focuswith'..aff, true end
    return
  end
  local switchname = serversetting_switchalias[word] or word
  if serversetting_switches[switchname] then
    if switch == nil then return end
    return switchname, switch
  end
  if serversetting_amounts[word] then return serversetting_amounts[word], tonumber(arg) end
end

-- the setting commands svof sent that the game hasn't answered: their
-- replies aren't the player's edits. One never answered stops waiting
sk.serversettings_pending = sk.serversettings_pending or {}

function sk.serversetting_sent(command)
  if not sk.customserverprios() then return end
  local name, value = serversetting_ofcommand(command)
  if not name then return end

  local pending = sk.serversettings_pending
  local entry = {name = name, value = value}
  pending[#pending+1] = entry
  tempTimer(10, function()
    for i, waiting in ipairs(pending) do
      if waiting == entry then table.remove(pending, i) break end
    end
  end)
end

local function serversetting_shown(value)
  if value == true then return "on" end
  if value == false then return "off" end
  return tostring(value)
end

local serversetting_curemethods = {
  Transmutation = {[true] = 'prefertrans', [false] = 'transonly'},
  Concoctions = {[true] = 'preferconc', [false] = 'conconly'},
}

-- svof's own focus off under cadmus, or clot off while corrupted, stays in
-- the game when the session ends before the affliction does, and a read at
-- the next login would take it for the player's. svo.serverprios.overrides
-- remembers each one svof sent, saved, until svof sends it back on or a read
-- shows it on. Every send of focus or clot goes through here, the toggles'
-- and serversettings_push's alike. setting is 'focus' or 'clot', and own
-- whether svof's off is in the game now. Clot can flip at every prompt while
-- health hovers around the corrupted floor, so a change is saved once, a few
-- seconds after the first one, and not at each flip: it only has to outlive
-- the session, and quitting saves everything anyway
local function serveroverride(setting, own)
  local overrides = svo.serverprios.overrides or {}
  if (overrides[setting] or false) == own then return end
  overrides[setting] = own or nil
  svo.serverprios.overrides = next(overrides) and overrides or nil
  -- a save already waiting writes this change too. sk outlives a class
  -- change, so the reloaded loader finds it
  if sk.serveroverride_savetimer then return end
  sk.serveroverride_savetimer = tempTimer(5, function()
    sk.serveroverride_savetimer = nil
    svo.serverprios_save()
  end)
end

local function serveroverridden(setting)
  return (svo.serverprios.overrides or {})[setting] == true
end

-- sets svof's options to the game's settings in values, a table by the
-- status's names, and svof's record of what the game has. Returns what
-- changed, as text. A value svof itself put there for the moment is left
-- alone: 0 for sipping it does itself, moss at 0 with vconfig moss off, focus
-- off under cadmus and clot off while corrupted, this session or an earlier
-- one
function sk.serversettings_follow(values)
  local read = sk.serverread
  local status = read.status or {}
  sk.priochangecache.special = sk.priochangecache.special or {}
  local cache = sk.priochangecache.special
  -- what changed as text, and the options that changed
  local changes, changed = {}, {}

  local function take(option, value)
    -- the player's vconfig change that waited for this read goes to the game,
    -- and isn't overwritten by it
    if value == nil or conf[option] == value or read.held[option] then return end
    changes[#changes+1] = ("%s %s (was %s)"):format(option, serversetting_shown(value), serversetting_shown(conf[option]))
    conf[option] = value
    changed[option] = true
  end

  for _, sip in ipairs({{'siphealth', 'healhealth'}, {'sipmana', 'healmana'}}) do
    local value = values[sip[1]]
    if type(value) == 'number' then
      cache[sip[2]] = value
      if not (value == 0 and not svo.serverignore[sip[2]]) then take(sip[1], value) end
    end
  end

  for _, moss in ipairs({'mosshealth', 'mossmana'}) do
    local value = values[moss]
    if type(value) == 'number' and not (value == 0 and not conf.moss) then take(moss, value) end
  end

  if type(values.focus) == 'boolean' then
    cache.focustoggle = values.focus
    if values.focus then serveroverride('focus', false) end
    if not (values.focus == false and conf.focus and (serveroverridden('focus') or not sk.canfocus())) then
      take('focus', values.focus)
    end
  end

  if type(values.clot) == 'boolean' then
    sk.clotting_on_serverside = values.clot
    if values.clot then serveroverride('clot', false) end
    if not (values.clot == false and conf.clot and (serveroverridden('clot') or not sk.canclot())) then
      take('clot', values.clot)
    end
  end

  if type(values.insomnia) == 'boolean' then
    cache.insomniatoggle = values.insomnia
    take('insomnia', values.insomnia)
  end

  if type(values.clotat) == 'number' then take('bleedamount', values.clotat) end
  if type(values.healthaffsabove) == 'number' then take('healthaffsabove', values.healthaffsabove) end
  if type(values.manathreshold) == 'number' then take('manause', values.manathreshold) end

  -- vconfig curemethod is the game's method and fallback together. A custom
  -- method is svof's own and has neither
  if values.method ~= nil or values.fallback ~= nil then
    local method, fallback = values.method, values.fallback
    if method == nil then method = status.method end
    if fallback == nil then fallback = status.fallback end
    local curemethod = serversetting_curemethods[method] and serversetting_curemethods[method][fallback]
    if curemethod and conf.curemethod ~= 'prefercustom' then take('curemethod', curemethod) end
  end

  if type(values.healthmana) == 'string' then cache.healthormana = values.healthmana:lower() end

  for _, aff in ipairs({'guilt', 'fulminated'}) do
    if type(values['focuswith'..aff]) == 'boolean' then take('focuswith'..aff, values['focuswith'..aff]) end
  end

  if changes[1] then
    if changed.siphealth or changed.mosshealth then signals.changed_maxhealth:emit() end
    if changed.sipmana or changed.manause then signals.changed_maxmana:emit() end
    if changed.curemethod then signals.curemethodchanged:emit() end
    signals.saveconfig:emit()
  end
  return changes
end

-- what the game's settings leave undone, by what svof knows of them. Each is
-- said once, and again only after it has gone away and come back
function sk.serversettings_warn()
  local read = sk.serverread
  local status = read.status
  if not status or not sk.customserverprios() then read.settingswarned = nil return end

  local warnings = {}
  if status.enabled == false and not conf.paused then
    warnings.enabled = "Curing is off in the game, so the server cures nothing. CURING ON turns it on."
  end
  if status.reporting == false then
    warnings.reporting = "Command reporting is off in the game, so Svof can't see what the server does. "
      .."CURING REPORTING ON turns it on."
  end
  if status.batch == false then
    warnings.batch = "Batch actions is off in the game, so the server cures one thing at a time. "
      .."CURING BATCH ON turns it on."
  end
  if status.defences == false and conf.keepup then
    warnings.defences = "Defence Upkeep is off in the game, so the defences left to the server aren't kept up. "
      .."Svof keeps up only its own. CURING DEFENCES ON turns it on, or move them to Svof in vshow server."
  elseif status.defences == true and not conf.keepup then
    warnings.defences = "Defence Upkeep is on in the game while Svof's keepup is off, so the server still keeps up "
      .."the defences left to it. CURING DEFENCES OFF stops it."
  end
  if status.sipping == false and (svo.serverignore.healhealth or svo.serverignore.healmana) then
    warnings.sipping = "Sipping is off in the game, so the health and mana left to the server aren't sipped. "
      .."CURING SIPPING ON turns it on, or move healhealth and healmana to Svof in vshow server."
  end
  if status.afflictions == false then
    warnings.afflictions = "Affliction Curing is off in the game, so the afflictions left to the server aren't cured. "
      .."Svof cures only its own. CURING AFFLICTIONS ON turns it on, or move them to Svof in vshow server."
  end
  if status.sipping ~= false then
    for _, sip in ipairs({{'siphealth', 'healhealth', "health"}, {'sipmana', 'healmana', "mana"}}) do
      if not svo.serverignore[sip[2]] and (status[sip[1]] or 0) > 0 then
        warnings[sip[1]] = ("Svof sips %s itself and the game is set to sip it too, at %d%%. CURING %s 0 stops the "
          .."server, or leave %s to it in vshow server."):format(sip[3], status[sip[1]], sip[1]:upper(), sip[2])
      end
    end
  end

  local warned = read.settingswarned or {}
  for _, key in ipairs({'enabled', 'reporting', 'batch', 'defences', 'sipping', 'afflictions', 'siphealth', 'sipmana'}) do
    if warnings[key] and warned[key] ~= warnings[key] then svo.echof("%s", warnings[key]) end
  end
  read.settingswarned = warnings
end

local function serversettings_said(changes)
  if not changes[1] then return end
  svo.echof("Svof's settings now follow the game's: %s.", svo.concatand(changes))
end

-- once, until a status is read or svof starts asking afresh
function sk.serverstatus_warn()
  local read = sk.serverread
  if read.statuswarned then return end
  read.statuswarned = true
  svo.echof("The game didn't show its curing status, so Svof doesn't have your settings there. "
    .."CURING STATUS shows it to Svof again.")
end

-- waits 15 seconds for a status svof asked for
function sk.serverstatus_arm()
  local read = sk.serverread
  if read.statustimer then killTimer(read.statustimer) end
  read.statusaskedat = getEpoch()
  read.statustimer = tempTimer(15, function()
    read.statustimer = nil
    read.focusasked = nil
    if not read.statusasked then return end
    read.statusasked = nil
    sk.serverstatus_warn()
  end)
end

-- asks the game for its settings: the status, and CURING FOCUS for the two
-- focus switches the status doesn't show. Until the status arrives svof
-- doesn't know what the game has, and its own toggles wait
function sk.serversettings_ask()
  local read = sk.serverread
  read.status, read.statusother = nil, nil
  read.statusasked, read.focusasked = true, true
  read.statusretried, read.statuswarned = nil, nil
  read.held = {}

  sk.serverstatus_arm()

  sendAll("curing status", "curing focus", false)
end

-- for a toggle that has something to send and no status to go by: asks for the
-- status again, at most once a minute. An old status isn't used instead, as
-- the player may have changed the settings since
function sk.serverstatus_want()
  local read = sk.serverread
  -- a read svof asked for that is still in flight is inside the minute
  if svo.logging_in or conf.paused or read.statusreading then return end
  if read.statusaskedat and getEpoch() - read.statusaskedat < 60 then return end

  read.statusasked = true
  read.statusretried = nil
  sk.serverstatus_arm()
  sendAll("curing status", false)
end

-- a whole status was read
function sk.serversettings_taken()
  if not sk.customserverprios() then return end
  local read = sk.serverread
  read.statuswarned = nil
  serversettings_said(sk.serversettings_follow(read.status))
  -- CURING FOCUS, asked for with the status, still shows focus as it was
  -- before a change that waited, so that one is kept until its reply ends, or
  -- for 15 seconds, in case the reply is lost
  local held = read.held
  held.insomnia = nil
  if not read.focusasked then
    held.focus = nil
  elseif held.focus then
    tempTimer(15, function() held.focus = nil end)
  end
  sk.serversettings_warn()
  -- what waited for the status goes now, if it still applies. Focus and clot
  -- go at the status's prompt, as their toggles run at every prompt: not here,
  -- as CURING FOCUS can still be on its way
  sk.toggleinsomniaserver()
end

function sk.serverfocus_stop()
  local read = sk.serverread
  read.focusreading = nil
  if read.focusreader then killTrigger(read.focusreader); read.focusreader = nil end
end

-- every line after the first of CURING FOCUS, which ends at the prompt. The
-- game shows a guilt or fulminated switch only while it is off, so one with
-- no line is on. The game prints the first two lines whether focusing is on
-- or off, so a reply without its second line was cut short and says nothing
-- about the switches
function sk.serverfocus_line(isprompt)
  if not isprompt then return end
  local read = sk.serverread
  local reading = read.focusreading
  sk.serverfocus_stop()
  read.focusasked = nil
  if read.status then read.held.focus = nil end
  if not (reading and reading.whole and sk.customserverprios()) then return end

  local on = {}
  for _, aff in ipairs({'guilt', 'fulminated'}) do
    if reading['focuswith'..aff] == nil then on['focuswith'..aff] = true end
  end
  if not next(on) then return end
  serversettings_said(sk.serversettings_follow(on))
end

-- the game's line about one setting: its reply to a command, or a line of
-- CURING FOCUS
function sk.serversetting_line(text)
  local name, value, shown = serversetting_of(text)
  if not name then return end
  local read = sk.serverread

  if shown then
    if read.focusasked then deleteLine() end
    if name == 'focus' then
      -- its first line
      sk.serverfocus_stop()
      read.focusreading = {}
      read.focusreader = tempRegexTrigger("^", "svo.sk.serverfocus_line(isPrompt())")
    elseif read.focusreading then
      if name == 'focusoverherbs' then read.focusreading.whole = true else read.focusreading[name] = value end
    end
    -- the line can be older than a focus change that is waiting or on its way
    if name == 'focus' then
      if read.held.focus then return end
      for _, waiting in ipairs(sk.serversettings_pending) do
        if waiting.name == 'focus' then return end
      end
    end
  else
    local pending = sk.serversettings_pending
    for i, waiting in ipairs(pending) do
      if waiting.name == name and (waiting.value == nil or waiting.value == value) then
        -- svof's own command: the game has the value, and svof's options
        -- are where it sent it from
        table.remove(pending, i)
        if read.status then read.status[name] = value end
        sk.serversettings_warn()
        return
      end
    end
  end

  if not sk.customserverprios() then return end
  -- a change made in game is later than a vconfig change that still waits.
  -- CURING FOCUS only shows the setting
  if not shown then read.held[name] = nil end
  -- the focus switches aren't in the status, so they are taken without one
  if read.status then read.status[name] = value end
  if not read.status and not name:find("^focuswith") then return end
  serversettings_said(sk.serversettings_follow({[name] = value}))
  sk.serversettings_warn()
end

-- the game's lines about its affliction priorities, other than a list's own:
-- a list's header, a curingset switch, a changed entry, a stack the
-- affliction can't have, and a reset
function sk.serverprio_line(text)
  local read = sk.serverread

  local set = text:match(serverlist_header)
  if set then
    serverlist_stop()
    -- the game lists the curingset in use, and names it
    read.active = set:lower()
    read.list = {set = read.active, entries = {}, levels = {}, lines = 0}
    -- why svof asked for this set's list, if it did
    if read.asked and read.asked[read.active] then
      read.list.asked = read.asked.why
    elseif svofsets[read.active] and read.opening and (read.opening.normal or read.opening.slowcuring) then
      -- the other one, when the game refused the switch, isn't the player's
      -- to take either
      read.list.asked = 'open'
    end
    if read.list.asked then deleteLine() end
    read.reader = tempRegexTrigger("^", "svo.sk.serverlist_line(line, isPrompt())")
    return
  end

  if text == "Curing Status:" then
    sk.serverstatus_stop()
    read.statusreading = {known = {}, other = {}, lines = 0, asked = read.statusasked}
    if read.statusasked then
      read.statusasked = nil
      deleteLine()
    end
    read.statusreader = tempRegexTrigger("^", "svo.sk.serverstatus_line(line, isPrompt())")
    return
  end

  set = text:match("^" .. serverswitch_opening .. "(%w+) set%.$")
  if set then
    read.active = set:lower()
    return
  end

  -- a line that opens like either of those but names a set svof can't read:
  -- the set in use is now one it doesn't know, and later changes mustn't be
  -- filed into the one before
  if text:find(serverlist_opening, 1, true) == 1
    or text:find(serverswitch_opening, 1, true) == 1 then
    serverlist_stop()
    read.active = nil
    return
  end

  set = text:match("^Your defence priorities for curing set (%w+):$")
  if set then
    sk.serverdeflist_stop()
    read.active = set:lower()
    read.deflist = {set = read.active, entries = {}, lines = 0,
      asked = read.defasked or (read.opening and read.opening.defences and 'open')}
    read.defasked = nil
    if read.deflist.asked then deleteLine() end
    read.defreader = tempRegexTrigger("^", "svo.sk.serverdeflist_line(line, isPrompt())")
    return
  end

  -- a defence list's header naming a set svof can't read: as above for an
  -- affliction list's
  if text:find("Your defence priorities for curing set ", 1, true) == 1 then
    sk.serverdeflist_stop()
    read.defasked = nil
    read.active = nil
    return
  end

  local def, defnumber = text:match("^You have set the '(.-)' defence to the (%d+) priority%.$")
  if def then
    if read.active then sk.serverdefs_confirmed(read.active, def, tonumber(defnumber)) end
    return
  end

  local entry, number = text:match("^You have set the '(.-)' affliction to the (%d+) priority%.$")
  if entry then
    number = tonumber(number)
    -- only into a set that was read whole: one entry alone would pass for
    -- knowing the set, and without the set in use there is nowhere to put it
    if read.active and sk.serverentry(entry) and number >= 1 and number <= 26 then
      local entries = read.sets[read.active]
      if entries then entries[entry] = number end
      sk.serverprios_confirmed(read.active, entry, number)
    end
    return
  end

  local aff, most = text:match("^The (%w+) affliction can only have up to (%d+) stacks%.$")
  if aff then
    read.maxstacks[aff] = tonumber(most)
    sk.serverprios_stacklimit(aff, tonumber(most))
    return
  end

  if text == "All your curing affliction priorities have been reset to defaults." then
    -- the game resets only the curingset in use, stack entries included, and
    -- its defaults aren't known until the list is read again. Without the
    -- set in use, any of them could be the one that was reset
    serverlist_stop()
    if read.active then
      read.sets[read.active] = nil
    else
      read.sets = {}
    end
    -- the player's own numbers are the game's defaults now: read them, and
    -- then put back at 26 what svof keeps there. A reset of another
    -- curingset, such as DEFAULT, leaves svof's alone
    if sk.customserverprios() and (not read.active or svofsets[read.active]) then sk.serverprios_ask('reset') end
  end
end

-- names svof sends that the game takes and lists under another: CURING
-- PRIORITY BLIND 26 answers "You have set the 'blindness' affliction"
sk.serverlistnames = {blind = 'blindness', deaf = 'deafness'}

-- the name the game's priority list has for each affliction action, and the
-- action each of its names stands for. An action's name is its gamename where
-- svof sets one, else the name GMCP reports it by (sstosvoa): sleep is
-- sleeping. One with neither is svof's own and has no priority in the game,
-- such as paradox, hoisted, or lust, svof's lovers action, which the game
-- handles with CURING REJECTION. Where two actions have one name, the one the
-- game reports it as has it
function sk.serverprionames()
  local toserver, toaction = {}, {}

  for ssa, svoa in pairs(svo.dict.sstosvoa) do
    if type(svoa) == 'string' then toaction[ssa] = svoa end
  end

  for action, entry in pairs(svo.dict) do
    if type(entry) == 'table' and type(entry.aff) == 'table' and not entry.aff.notagameaff then
      local name = entry.gamename or svo.dict.svotossa[action]
      if name then
        name = sk.serverlistnames[name] or name
        if not toaction[name] or toaction[name] == action or not svo.dict.sstosvoa[name] then
          toserver[action] = name
          toaction[name] = action
        end
      end
    end
  end

  return toserver, toaction
end

-- the entries of a read set that svof has no action for, sorted
function sk.serverunmapped(set)
  local _, toaction = sk.serverprionames()
  local unmapped = {}

  for entry in pairs(sk.serverread.sets[set] or {}) do
    if not toaction[(sk.serverentry(entry))] then unmapped[#unmapped+1] = entry end
  end

  table.sort(unmapped)
  return unmapped
end

--[[ the player's own affliction priorities: vconfig serverprios custom ]]

-- In custom mode svof doesn't work out the game's affliction priorities from
-- its own lists. svo.serverprios holds the player's numbers for each
-- curingset, taken from the game's list and kept up from the lines confirming
-- a change, so a number set in game stays. svof still keeps at 26 what it
-- cures itself or is told to ignore, and gives the player's number back
-- afterwards. The defence numbers are the player's too, for each defence
-- mode, while keepup still decides which defences are on the server's list
-- (below).

function sk.customserverprios()
  return (conf.serverside and conf.serverprios == 'custom') and true or false
end

-- the curingset svof keeps the game on: slowcuring during aeon and
-- retardation, which auto mode needs for its own slow curing numbers. In
-- custom mode vconfig slowcuringset off keeps it on normal, and svof visits
-- slowcuring only to send what belongs there. conf.serverprios is what
-- counts, not whether serverside is on, so it answers for the mode being
-- switched to, even before serverside is on
function sk.keptcuringset()
  if not sys.sync then return 'normal' end
  if conf.serverprios == 'custom' and conf.slowcuringset == false then return 'normal' end
  return 'slowcuring'
end

-- the other of the two
function sk.otherserverset()
  return sk.keptcuringset() == 'slowcuring' and 'normal' or 'slowcuring'
end

-- the queue whose reset reaches the set auto keeps the game on: in aeon the
-- game may be on normal, if custom mode was keeping it there, and the slow
-- queue switches to slowcuring first and stays
function sk.autoresetqueue()
  return sys.sync and "slow" or "current"
end

-- puts the game on the curingset svof keeps it on
function sk.curingset_update()
  if not conf.serverside then return end
  svo.sendc("curingset switch "..sk.keptcuringset())
end

local serversets = {'normal', 'slowcuring'}

-- whether svof keeps an affliction action at 26 on the server: the test the
-- sync uses for the afflictions it sends 26 for (sk.splitdefs)
local function serverkeeps26(action)
  local entry = svo.dict[action]
  return (entry and entry.aff and sk.shouldignoreserverside(action)) and true or false
end

-- the number auto mode gives each affliction action in a curingset: its place
-- in its balance's list, 25 at most. For an action on several balances, the
-- most important place
function sk.autoserverprios(set)
  local numbers = {}

  local function place(balance, list)
    for i = 1, #list do
      local action = list[i]
      local entry = svo.dict[action]
      local onbalance = entry and entry[balance]
      if entry and type(entry.aff) == 'table' and not entry.aff.notagameaff and type(onbalance) == 'table'
        and not onbalance.def and not onbalance.uncurable and not onbalance.irregular then
        local number = i > 25 and 25 or i
        if not numbers[action] or number < numbers[action] then numbers[action] = number end
      end
    end
  end

  if set == 'slowcuring' then
    for balance, list in pairs(sk.splitbals(svo.prio.getsortedlist('slowcuring'))) do place(balance, list) end
  else
    for _, balance in ipairs({'herb', 'smoke', 'salve', 'sip', 'purgative', 'physical', 'moss', 'misc'}) do
      place(balance, svo.prio.getsortedlist(balance))
    end
  end

  return numbers
end

-- what svof last sent for each entry of each curingset, so a number isn't
-- sent again; emptied whenever the game's numbers may have moved without it
local function serverprios_forgetsent()
  sk.serverprios_sent = {normal = {}, slowcuring = {}}
end
serverprios_forgetsent()

-- what svof sent that the game hasn't confirmed yet, for each entry of each
-- curingset: the numbers in the order they went out, each with when. A
-- confirmation of one of them is svof's own send and not the player's edit.
-- One the game never confirms is dropped after a while, so a lost line or a
-- refused command doesn't leave it waiting. A class change reruns this
-- loader with sends still on their way, so it keeps them
sk.serverprios_pending = sk.serverprios_pending or {normal = {}, slowcuring = {}}
-- in seconds, long enough for a whole table paced under the game's limit
local serverpending_life = 60

-- defences have a table of their own, sk.serverdefs_pending: blindness is
-- both an affliction and a defence. unsent is how many of the entry's last
-- records are of sends that haven't gone out yet, when this one goes out
-- ahead of them
local function serverprios_pend(set, entry, number, from, unsent)
  local pending = (from or sk.serverprios_pending)[set]
  pending[entry] = pending[entry] or {}
  local list = pending[entry]
  table.insert(list, #list + 1 - math.min(unsent or 0, #list), {number = number, at = getEpoch()})
end

-- whether a number svof sent for an entry can still be confirmed
local function serverprios_onway(set, entry, from)
  for _, record in ipairs((from or sk.serverprios_pending)[set][entry] or {}) do
    if getEpoch() - record.at <= serverpending_life then return true end
  end
  return false
end

-- whether a confirmed number is one svof sent. It and what was sent before it
-- stop waiting: the game confirms in the order sent, so those were lost
local function serverprios_unpend(set, entry, number, from)
  local pending = (from or sk.serverprios_pending)[set]
  local list = pending[entry]
  if not list then return false end

  local now, own = getEpoch(), false
  while list[1] and now - list[1].at > serverpending_life do table.remove(list, 1) end
  for i = 1, #list do
    if list[i].number == number then
      for _ = 1, i do table.remove(list, 1) end
      own = true
      break
    end
  end

  if not list[1] then pending[entry] = nil end
  return own
end

-- sends an entry's number to a curingset: unweavingmind(2) goes as
-- unweavingmind2
local function serverprios_sendentry(set, entry, number)
  local sent = sk.serverprios_sent[set]
  -- nil is an entry svof has no number for
  if not number or sent[entry] == number then return end
  sent[entry] = number

  local name, stack = sk.serverentry(entry)
  -- the name the game is known to take, which it confirms under the listed one
  for sendname, listname in pairs(sk.serverlistnames) do
    if listname == name then name = sendname end
  end
  local prio = name .. (stack or "") .. " " .. number
  -- the same entry and number already waiting this tick goes out only once,
  -- so it's confirmed only once
  local queue = set == 'slowcuring' and sk.affqueueslow or sk.affqueue
  if not table.contains(queue, " "..prio) then serverprios_pend(set, entry, number) end
  svo.sendcuringprio(prio, 'affliction', set == 'slowcuring')
end

-- the entry the game lists for a name svof sent, or nil: unweavingmind2 is
-- unweavingmind(2), and blind is blindness
local function serverprios_listedentry(sendname)
  local base, stack = sendname:match("^(.-)(%d+)$")
  local entry
  if base and base ~= "" then
    entry = (sk.serverlistnames[base] or base) .. "(" .. stack .. ")"
  else
    entry = sk.serverlistnames[sendname] or sendname
  end
  return sk.serverentry(entry) and entry or nil
end

-- what a priority command sets: {entry, number} for each, by the name the
-- game confirms it under, and whether they are defences. A reset of a whole
-- list has none
local function serverprios_commandentries(command)
  local entries = {}
  local defences = command:match("^curing priority defence (.+)$")
  if defences then
    -- the list's own reset has no entries
    if defences == "list reset" then return entries, true end
    for name, value in defences:gmatch("(%S+) (%S+)") do
      -- the game confirms a reset as 0
      local number = value == 'reset' and 0 or tonumber(value)
      if number then entries[#entries+1] = {sk.serverlistnames[name] or name, number} end
    end
    return entries, true
  end

  local afflictions = command:match("^curing priority (.+)$")
  for name, number in (afflictions or ""):gmatch("(%S+) (%d+)") do
    local entry = serverprios_listedentry(name)
    if entry then entries[#entries+1] = {entry, tonumber(number)} end
  end
  return entries, false
end

-- how many sends of an entry to a curingset haven't gone out: in commands
-- waiting their turn under the game's limit, and in this tick's queue. Their
-- records are the entry's last ones, as they go out last, but not every send
-- has one: a send queued in auto mode has none, and neither does the same
-- entry and number queued again as a command too long is flushed, which goes
-- out twice and waits once. So the callers take no more than the entry's list
-- has
local function serverprios_unsent(set, entry, defence)
  local queue = set == 'slowcuring' and 'slow' or 'normal'
  local commands = {}
  for _, use in ipairs(sk.priopending or {}) do
    if use.queue == queue then commands[#commands+1] = use.what end
  end
  local tick
  if defence then
    tick = set == 'slowcuring' and sk.defqueueslow or sk.defqueue
  else
    tick = set == 'slowcuring' and sk.affqueueslow or sk.affqueue
  end
  commands[#commands+1] = (defence and "curing priority defence" or "curing priority") .. table.concat(tick or {})

  local count = 0
  for _, command in ipairs(commands) do
    local entries, defences = serverprios_commandentries(command)
    if defences == defence then
      for _, sets in ipairs(entries) do
        if sets[1] == entry then count = count + 1 end
      end
    end
  end
  return count
end

-- the game refused a priority command past its spam limit, and
-- svo.hitpriospamlimit sent the recent ones again: the game confirms each
-- entry in them a second time, so each waits again. They go out ahead of
-- what hasn't gone out yet, so they wait ahead of it too. queue is "normal"
-- or "slow" for that curingset; a command for the one in use is a reset, and
-- has no entries
function sk.onprioresend(command, queue)
  if not sk.customserverprios() then return end
  local set = (queue == 'slow' and 'slowcuring') or (queue == 'normal' and 'normal') or nil
  if not set then return end

  local entries, defences = serverprios_commandentries(command)
  local from = defences and sk.serverdefs_pending or nil
  for _, sets in ipairs(entries) do
    local entry, number = sets[1], sets[2]
    serverprios_pend(set, entry, number, from, serverprios_unsent(set, entry, defences))
  end
end

-- a class change drops every priority command that hasn't gone out: their
-- records stop waiting, and so does an edit of the player's one of them
-- carried, which never reached the game
function sk.serverprios_dropunsent()
  for _, set in ipairs(serversets) do
    for _, defence in ipairs({false, true}) do
      local pending = (defence and sk.serverdefs_pending or sk.serverprios_pending)[set]
      local edits = not defence and sk.serverprios_edits and sk.serverprios_edits[set] or {}
      for entry, list in pairs(pending) do
        for _ = 1, math.min(serverprios_unsent(set, entry, defence), #list) do
          local record = table.remove(list)
          if edits[entry] == record.number then edits[entry] = nil end
        end
        if not list[1] then pending[entry] = nil end
      end
    end
  end
end

-- afflictions the game has that its list can lack: a reset set's list has
-- neither blindness nor deafness, and no captured list has dazzled, though
-- CURING PRIORITY takes it (the user, 2026-12-22)
local serverunlisted = {blindness = true, deafness = true, dazzled = true}

-- vignore <aff> <count> in custom mode: the server leaves one stack of a
-- counted affliction alone. svo.serverprios.stackignore has them by the game's
-- name, {unweavingmind = {[2] = true}}, for both curingsets. They never go
-- into svo.ignore, which every curing check takes as the whole affliction
local function serverstackignored(entry)
  local name, stack = sk.serverentry(entry)
  local ignored = stack and svo.serverprios.stackignore and svo.serverprios.stackignore[name]
  return (ignored and ignored[stack]) and true or false
end

-- the stack entries svof made in the game for a stack ignore, and that the
-- player never gave a number, for each curingset. The game can't remove a
-- stack entry, so one svof made follows the plain entry, as a stack without
-- its own entry does
local function servermade(set)
  svo.serverprios.made = svo.serverprios.made or {}
  svo.serverprios.made[set] = svo.serverprios.made[set] or {}
  return svo.serverprios.made[set]
end

-- the entries of a curingset that are an affliction's: its plain one, and its
-- stack entries in the table, made by svof, or ignored. A name the table
-- doesn't have is one the game might not know, so svof sends nothing for it,
-- bar the ones the list can lack
local function serverprios_entriesof(set, name)
  local numbers, seen, entries = svo.serverprios[set], {}, {}
  local function add(entry)
    if not seen[entry] then seen[entry] = true; entries[#entries+1] = entry end
  end

  if numbers[name] or serverunlisted[name] then add(name) end
  for _, from in ipairs({numbers, servermade(set)}) do
    for entry in pairs(from) do
      local entryname, stack = sk.serverentry(entry)
      if stack and entryname == name then add(entry) end
    end
  end
  local ignored = svo.serverprios.stackignore and svo.serverprios.stackignore[name]
  for stack in pairs(ignored or {}) do add(name .. "(" .. stack .. ")") end
  return entries
end

-- Tactical overrides: numbers svof moves for a while on top of the table, and
-- gives back afterwards. They never go into the table. pva, avs and pvd each
-- swap two afflictions' numbers and stay on until used again, a restart
-- included. svo.serverprios.toggles has them in the order they went on, and a
-- later one swaps what the earlier ones left. Autoslick puts asthma first
sk.serverswaps = {
  pva = {'paralysis', 'asthma'},
  avs = {'slickness', 'impatience'},
  pvd = {'paralysis', 'darkshade'},
}

-- the curingsets autoslick has put asthma first in
sk.serverslick = {}

-- the number a tactical override gives each plain entry of a curingset it
-- moves. A 26 svof keeps an affliction at still comes first
local function serverprios_moved(set, toserver)
  local numbers = svo.serverprios[set] or {}
  local moved = {}
  local function now(entry) return moved[entry] or numbers[entry] end

  for _, toggle in ipairs(svo.serverprios.toggles or {}) do
    local pair = sk.serverswaps[toggle]
    local a, b = pair and toserver[pair[1]], pair and toserver[pair[2]]
    local na, nb = a and now(a), b and now(b)
    if na and nb then moved[a], moved[b] = nb, na end
  end

  local asthma = toserver.asthma
  if sk.serverslick[set] and asthma and numbers[asthma] then
    -- what is first makes room, so asthma is first alone
    local first = {}
    for entry in pairs(numbers) do
      if entry ~= asthma and not select(2, sk.serverentry(entry)) and now(entry) == 1 then first[#first+1] = entry end
    end
    for _, entry in ipairs(first) do moved[entry] = 2 end
    moved[asthma] = 1
  end

  return moved
end

-- the number the game should have for an entry of a curingset: 26 for what
-- svof keeps there and for an ignored stack, else a tactical override's, else
-- the table's. A stack entry svof made has its plain entry's. action, when
-- given, is the entry's, so toaction isn't needed
local function serverprios_want(set, entry, toaction, moved, action)
  local name, stack = sk.serverentry(entry)
  action = action or toaction[name]
  if action and serverkeeps26(action) then return 26 end
  if stack and serverstackignored(entry) then return 26 end

  local numbers = svo.serverprios[set]
  if moved[entry] or numbers[entry] then return moved[entry] or numbers[entry] end
  if stack and servermade(set)[entry] then return moved[name] or numbers[name] end
end

-- every action svof keeps at 26, and every affliction with a stack ignored
local function serverprios_overridden(toserver, toaction)
  local actions = {}
  for action in pairs(toserver) do
    if serverkeeps26(action) then actions[action] = true end
  end
  for name in pairs(svo.serverprios.stackignore or {}) do
    if toaction[name] then actions[toaction[name]] = true end
  end
  return actions
end

-- what the tactical overrides moved when they were last sent, for each
-- curingset, so an entry they stop moving gets its number back
sk.serverprios_lastmoved = {normal = {}, slowcuring = {}}

-- puts back the 26s, and the numbers after them, of every overridden action
local function serverprios_refreshoverridden(toserver, toaction)
  for action in pairs(serverprios_overridden(toserver, toaction)) do sk.serverprios_refresh(action, toserver) end
end

-- sends a curingset what svof expects the game to have for each entry of the
-- table and each stack entry svof made, where it differs from what was sent
local function serverprios_sendset(set, toserver, toaction)
  local moved = serverprios_moved(set, toserver)
  sk.serverprios_lastmoved[set] = moved
  for _, from in ipairs({svo.serverprios[set], servermade(set)}) do
    for entry in pairs(from) do
      serverprios_sendentry(set, entry, serverprios_want(set, entry, toaction, moved))
    end
  end
end

-- sends what the tactical overrides move now, and gives back what they no
-- longer do
function sk.serverprios_applymoves()
  if not sk.customserverprios() or svo.logging_in then return end

  local toserver, toaction = sk.serverprionames()
  for _, set in ipairs(serversets) do
    local numbers = svo.serverprios[set]
    if numbers and next(numbers) then
      local moved = serverprios_moved(set, toserver)
      local touched = {}
      for entry in pairs(sk.serverprios_lastmoved[set]) do touched[entry] = true end
      for entry in pairs(moved) do touched[entry] = true end
      sk.serverprios_lastmoved[set] = moved

      for entry in pairs(touched) do
        local want = serverprios_want(set, entry, toaction, moved)
        if want then serverprios_sendentry(set, entry, want) end
      end
    end
  end
end

-- pva, avs and pvd in custom mode: the swap of svof's own list happens as it
-- always has, and this one moves the server's numbers
function sk.serverprios_toggle(name)
  local pair = sk.serverswaps[name]
  if not pair or not sk.customserverprios() then return end

  local toggles = svo.serverprios.toggles or {}
  svo.serverprios.toggles = toggles
  local on = true
  for i = #toggles, 1, -1 do
    if toggles[i] == name then table.remove(toggles, i); on = false end
  end
  if on then toggles[#toggles+1] = name end

  svo.serverprios_save()
  sk.serverprios_applymoves()

  if on then
    svo.echof("Swapped the serverside numbers of %s and %s, until you use %s again.", pair[1], pair[2], name)
  else
    svo.echof("Gave %s and %s their own serverside numbers back.", pair[1], pair[2])
  end
end

-- autoslick in custom mode. With asthma and slickness, and paralysis or
-- impatience at asthma's number or before it, the server cures asthma first,
-- until slickness or asthma is gone. As with svof's own lists, two
-- afflictions alone don't need it
function sk.serverprios_autoslick()
  if not sk.customserverprios() then return end

  local affl = svo.affl
  local both = conf.autoslick and affl.slickness and affl.asthma
  local toserver, toaction
  local on, off = false, false

  for _, set in ipairs(serversets) do
    local numbers = svo.serverprios[set]
    if not both then
      if sk.serverslick[set] then sk.serverslick[set] = nil; off = true end
    elseif not sk.serverslick[set] and numbers and next(numbers) and table.size(affl) > 2 then
      if not toserver then toserver, toaction = sk.serverprionames() end
      local moved = serverprios_moved(set, toserver)
      local function now(action)
        local entry = toserver[action]
        return entry and serverprios_want(set, entry, toaction, moved)
      end
      local asthma, paralysis, impatience = now('asthma'), now('paralysis'), now('impatience')
      if asthma and asthma < 26 and ((paralysis and paralysis <= asthma) or (impatience and impatience <= asthma)) then
        sk.serverslick[set] = true
        on = true
      end
    end
  end

  if not on and not off then return end
  sk.serverprios_applymoves()
  if on then
    echo'\n' svo.echof("Asthma and slickness, with paralysis or impatience before asthma: the server cures asthma first for now.")
  else
    echo'\n' svo.echof("Gave asthma its serverside number back.")
  end
end

-- vignore <aff> <count>: the server leaves one stack of an affliction alone,
-- or cures it again
function sk.serverprios_stackignore(action, count)
  if not sk.customserverprios() then
    svo.echof("Only serverside can ignore one stack of an affliction, and Svof does that in custom mode "
      .."(vconfig serverprios custom). vignore %s ignores all of it.", tostring(action))
    return
  end

  local toserver = sk.serverprionames()
  local entry, name = svo.dict[action], toserver[action]
  if not (entry and entry.count ~= nil and name) then
    svo.echof("Svof doesn't count stacks of %s, so it has no stack to ignore.", tostring(action))
    return
  end
  if not svo.serverignore[action] then
    svo.echof("Svof cures %s itself, and its own curing can't tell stacks apart. To ignore one stack, leave "
      .."%s to serverside first (vshow serverside).", action, action)
    return
  end
  if count < 2 then
    svo.echof("Stack 1 is %s's plain entry, which also stands for every stack without a number of its own. "
      .."vignore %s ignores all of it.", action, action)
    return
  end
  local most = sk.serverread.maxstacks[name]
  if most and count > most then
    svo.echof("%s can only have up to %d stacks.", action, most)
    return
  end

  svo.serverprios.stackignore = svo.serverprios.stackignore or {}
  local stacks = svo.serverprios.stackignore[name] or {}
  svo.serverprios.stackignore[name] = stacks
  local on = not stacks[count]
  stacks[count] = on or nil
  if not next(stacks) then svo.serverprios.stackignore[name] = nil end
  if not next(svo.serverprios.stackignore) then svo.serverprios.stackignore = nil end

  -- the game has no entry for that stack yet, so svof makes one
  local stackentry = name .. "(" .. count .. ")"
  if on then
    for _, set in ipairs(serversets) do
      if not (svo.serverprios[set] or {})[stackentry] then servermade(set)[stackentry] = true end
    end
  end

  signals.saveconfig:emit()
  sk.serverprios_refresh(action, toserver)

  if on then
    svo.echof("The server won't cure %s at %d stacks now. Use vignore %s %d again to undo it.", action, count, action, count)
  else
    svo.echof("The server cures %s at %d stacks again.", action, count)
  end
end

-- the game refused a stack number: it says how many stacks the affliction
-- can have, so an ignore of a stack past that goes
function sk.serverprios_stacklimit(name, most)
  local stacks = svo.serverprios.stackignore and svo.serverprios.stackignore[name]
  if not stacks then return end

  local dropped = {}
  for stack in pairs(stacks) do
    if stack > most then
      stacks[stack] = nil
      dropped[#dropped+1] = stack
      for _, set in ipairs(serversets) do servermade(set)[name .. "(" .. stack .. ")"] = nil end
    end
  end
  if not next(stacks) then svo.serverprios.stackignore[name] = nil end
  if not next(svo.serverprios.stackignore) then svo.serverprios.stackignore = nil end
  if not dropped[1] then return end

  table.sort(dropped)
  signals.saveconfig:emit()
  svo.echof("The game says %s can only have up to %d stacks, so Svof stopped ignoring stack %s.", name, most,
    table.concat(dropped, ", "))
end

-- the stack ignores, for vshow ignore: {name, stack, action}, sorted
function sk.serverprios_stackignores()
  local _, toaction = sk.serverprionames()
  local list = {}
  for name, stacks in pairs(svo.serverprios.stackignore or {}) do
    for stack in pairs(stacks) do list[#list+1] = {name, stack, toaction[name] or name} end
  end
  table.sort(list, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
  return list
end

-- sends an action's entries what they should have now, in both curingsets:
-- 26 while svof keeps the affliction there or ignores a stack, and the
-- player's numbers otherwise
function sk.serverprios_refresh(action, toserver)
  if not sk.customserverprios() or svo.logging_in then return end

  toserver = toserver or sk.serverprionames()
  local name = toserver[action]
  if not name then return end

  local keeps26 = serverkeeps26(action)
  for _, set in ipairs(serversets) do
    local numbers = svo.serverprios[set]
    -- a set that was never read has no numbers to give back
    if numbers and next(numbers) then
      local moved = keeps26 and {} or serverprios_moved(set, toserver)
      for _, entry in ipairs(serverprios_entriesof(set, name)) do
        local want = serverprios_want(set, entry, nil, moved, action)
        if want then
          serverprios_sendentry(set, entry, want)
        elseif sk.serverprios_sent[set][entry] == 26 then
          -- svof put it at 26 and the player never gave it a number
          local auto = sk.autoserverprios(set)[action]
          if auto then serverprios_sendentry(set, entry, auto) end
        end
      end
    end
  end
end

-- sends both curingsets the whole table, with the tactical overrides, and 26
-- for what svof keeps there
function sk.serverprios_send()
  if not sk.customserverprios() or svo.logging_in then return end

  serverprios_forgetsent()
  local toserver, toaction = sk.serverprionames()

  for _, set in ipairs(serversets) do
    local moved = serverprios_moved(set, toserver)
    sk.serverprios_lastmoved[set] = moved
    for entry in pairs(svo.serverprios[set] or {}) do
      serverprios_sendentry(set, entry, serverprios_want(set, entry, toaction, moved))
    end
  end

  serverprios_refreshoverridden(toserver, toaction)
end

-- takes a curingset's numbers as the game listed them. A 26 on an affliction
-- svof keeps at 26 is svof's and not the player's, so that entry keeps the
-- number the table had or, with fresh set, gets auto's. With fresh set, a
-- stack entry the table had and the game doesn't is sent again: auto mode's
-- reset clears them
function sk.serverprios_take(set, entries, fresh)
  local toserver, toaction = sk.serverprionames()
  local old = svo.serverprios[set] or {}
  local new, auto = {}, nil
  -- a number a tactical override moved is svof's, not the player's. After
  -- auto mode the game has auto's numbers, which no override moved
  local moved = fresh and {} or serverprios_moved(set, toserver)
  local oldmade, made = servermade(set), {}

  for entry, number in pairs(entries) do
    local name, stack = sk.serverentry(entry)
    local action = toaction[name]
    -- what the game has, so it isn't sent again, unless svof sent it another
    -- number since it was asked for the list
    if not sk.serverprios_pending[set][entry] then sk.serverprios_sent[set][entry] = number end
    if number == 26 and action and serverkeeps26(action) then
      auto = auto or sk.autoserverprios(set)
      if fresh then
        number = (not stack and auto[action]) or 26
      else
        number = old[entry] or (not stack and auto[action]) or 26
      end
    elseif moved[entry] and number == moved[entry] and old[entry] then
      number = old[entry]
    elseif stack and not old[entry] and (oldmade[entry] or serverstackignored(entry))
      and (number == 26 or number == entries[name]) then
      -- a stack entry svof made, at svof's 26 or at its plain entry's number
      number = nil
      made[entry] = true
    elseif number == 26 and serverstackignored(entry) then
      number = old[entry] or 26
    end
    new[entry] = number
  end

  -- an ignored stack the game lost to a reset is made again when it's sent
  for name, stacks in pairs(svo.serverprios.stackignore or {}) do
    for stack in pairs(stacks) do
      local entry = name .. "(" .. stack .. ")"
      if not new[entry] then made[entry] = true end
    end
  end

  svo.serverprios[set] = new
  svo.serverprios.made[set] = made

  if fresh then
    for entry, number in pairs(old) do
      local name, stack = sk.serverentry(entry)
      if stack and not new[entry] then
        new[entry] = number
        local action = toaction[name]
        serverprios_sendentry(set, entry, (action and serverkeeps26(action)) and 26 or number)
      end
    end
  end
end

-- whether the table can differ from what the game has: the lists asked for at
-- login, or at a refused switch to auto (sk.serverpriosmode), didn't come, or
-- the player hasn't said which numbers to keep.
-- read.unchecked has the lists that's so for
local function serverprios_unchecked()
  return next(sk.serverread.unchecked or {}) ~= nil
end

local function serverprios_checked(...)
  local unchecked = sk.serverread.unchecked or {}
  for _, list in ipairs({...}) do unchecked[list] = nil end
  -- leaving custom was refused until now
  if sk.serverread.refused and not next(unchecked) then
    sk.serverread.refused = nil
    svo.echof("Svof can save your serverside priorities now. To go to auto, use vconfig serverprios auto.")
  end
end

-- a list compared with the table: one that differs is unchecked again, though
-- an old link settled it while the list was on its way
local function serverprios_compared(list, differs)
  if differs then
    sk.serverread.unchecked = sk.serverread.unchecked or {}
    sk.serverread.unchecked[list] = true
  else
    serverprios_checked(list)
  end
end

-- asks the game for both curingsets' lists, the one in use last so it stays
-- in use. why is 'switch' when custom mode starts, 'reset' after a reset in
-- game, and 'login' to compare them with the table, at login or when svof
-- refuses to go to auto
function sk.serverprios_ask(why)
  local read = sk.serverread
  read.asked = {normal = true, slowcuring = true, why = why}
  read.logindiffs = nil
  if why == 'login' then read.unchecked = {normal = true, slowcuring = true, defences = true} end

  if read.askedtimer then killTimer(read.askedtimer) end
  read.askedtimer = tempTimer(15, function()
    read.askedtimer = nil
    if not read.asked then return end
    read.asked = nil
    -- auto mode has no use for them
    if not sk.customserverprios() then return end
    if why == 'login' then
      svo.echof("The game didn't list your serverside priorities, so Svof couldn't check them against its own.")
    else
      svo.echof("The game didn't list your serverside priorities, so Svof doesn't have them. "
        .."Use vconfig serverprios custom to ask again.")
    end
    sk.serverprios_offerrestore()
  end)

  local inuse, other = sk.keptcuringset(), sk.otherserverset()
  -- the defence list too, of the set in use only: the player's numbers are
  -- the same in both, and auto's places in it stay auto's (sk.serverdefs_read).
  -- A reset in game leaves the defences alone. It has a wait of its own, as
  -- the one above ends once both affliction lists are in, and a defence list
  -- that never comes mustn't make the player's own later one svof's
  if why ~= 'reset' then
    read.defasked = why
    if read.defaskedtimer then killTimer(read.defaskedtimer) end
    read.defaskedtimer = tempTimer(15, function()
      read.defaskedtimer = nil
      if read.defasked and read.refused and sk.customserverprios() then
        svo.echof("The game didn't list your serverside defences, so Svof couldn't check them against its own.")
      end
      read.defasked = nil
      -- for a defence list that never came
      sk.serverprios_offerrestore()
    end)
  end
  sendAll("curingset switch "..other, "curing priority list",
    "curingset switch "..inuse, "curing priority list", false)
  if why ~= 'reset' then send("curing priority defence list", false) end
end

local function serverprios_count(set)
  local count = 0
  for _ in pairs(svo.serverprios[set] or {}) do count = count + 1 end
  return count
end

-- where a listed curingset differs from what svof expects of it, sorted by
-- entry: {entry, the game's number, svof's}, with nil for a missing number.
-- svof expects its 26s and the tactical overrides that are on
local function serverprios_compare(set)
  local toserver, toaction = sk.serverprionames()
  local listed, numbers = sk.serverread.sets[set], svo.serverprios[set]
  local moved = serverprios_moved(set, toserver)
  local diffs = {}

  for entry, number in pairs(listed) do
    local expected = serverprios_want(set, entry, toaction, moved)
    if expected ~= number then diffs[#diffs+1] = {entry, number, expected} end
  end
  -- what svof expects that the game doesn't list: the table's entries, and
  -- the stack entries svof made or ignores
  local expected = {}
  for entry in pairs(numbers) do expected[entry] = true end
  for entry in pairs(servermade(set)) do expected[entry] = true end
  for name, stacks in pairs(svo.serverprios.stackignore or {}) do
    for stack in pairs(stacks) do expected[name .. "(" .. stack .. ")"] = true end
  end
  for entry in pairs(expected) do
    -- the list can lack these without the game having lost them
    if not listed[entry] and not serverunlisted[entry] then
      diffs[#diffs+1] = {entry, nil, serverprios_want(set, entry, toaction, moved)}
    end
  end

  table.sort(diffs, function(a, b) return a[1] < b[1] end)
  return diffs
end

-- a difference needs the player to choose, so it stands out in yellow
local serverdiffs_colour = "<255,255,0>"

-- the curingsets a comparison was of: only, or both after the login check
local function serversets_compared(only)
  return only and {only} or serversets
end

local function serverprios_showdiffs(diffs, only)
  local keep = only and ('"%s"'):format(only) or ""
  svo.echof(serverdiffs_colour .. "Warning: your serverside priorities in the game aren't the ones Svof has:")
  for _, set in ipairs(serversets_compared(only)) do
    for _, diff in ipairs(diffs[set]) do
      svo.echof(serverdiffs_colour .. "  %s set: %s is %s in the game and %s in Svof.", set, diff[1],
        diff[2] or "missing", diff[3] or "missing")
    end
  end

  svo.echofn("Keep ")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("the game's", ('svo.sk.serverprios_keepgame(%s)'):format(keep), "Take the game's numbers into Svof", true)
  setUnderline(false)
  echo(", or send ")
  setUnderline(true)
  echoLink("Svof's", ('svo.sk.serverprios_keepsvof(%s)'):format(keep), "Send Svof's numbers to the game", true)
  setUnderline(false)
  echo(".\n")
end

-- after a comparison: the game's numbers go into the table, for both
-- curingsets or for the only one compared. In that one, only what was told as
-- different (read.told, by curingset) changes, and nothing svof has a send of
-- on its way. What the list can lack was never compared, so the table keeps it
function sk.serverprios_keepgame(only)
  local read = sk.serverread
  local sets = serversets_compared(only)
  for _, set in ipairs(sets) do
    if not sk.customserverprios() or not read.sets[set] then
      svo.echof("Svof doesn't have %s any more, so nothing changed.",
        only and "the game's list" or "both of the game's lists")
      return
    end
  end

  for _, set in ipairs(sets) do
    local entries, listed = {}, read.sets[set]
    for entry, number in pairs(listed) do entries[entry] = number end
    local function keeps(entry)
      if serverunlisted[entry] and not listed[entry] then return true end
      return only and (not (read.told and read.told[set] and read.told[set][entry]) or serverprios_onway(set, entry))
    end
    local old, oldmade = svo.serverprios[set], servermade(set)
    sk.serverprios_take(set, entries)
    for entry in pairs(entries) do
      if keeps(entry) then svo.serverprios[set][entry] = old[entry] end
    end
    for entry, number in pairs(old) do
      if keeps(entry) then svo.serverprios[set][entry] = number end
    end
    for entry in pairs(oldmade) do
      if keeps(entry) then svo.serverprios.made[set][entry] = true end
    end
  end
  -- what svof keeps at 26 stays there, and the tactical overrides that are on
  -- stay on
  local toserver, toaction = sk.serverprionames()
  serverprios_refreshoverridden(toserver, toaction)
  sk.serverprios_applymoves()
  signals.saveconfig:emit()
  for _, set in ipairs(sets) do
    -- an old list's link takes only what that list told, and more can differ
    -- by now
    local left = false
    for _, diff in ipairs(only and serverprios_compare(set) or {}) do
      if (diff[2] or diff[3]) and not serverprios_onway(set, diff[1]) then left = true end
    end
    serverprios_compared(set, left)
  end
  svo.echof("Kept the game's serverside priorities.")
  local names = sk.serverprionames()
  for action in pairs(names) do sk.serverprios_checknocure(action, names) end
end

-- after a comparison: the game gets what svof expects it to have, in both
-- curingsets or in the only one compared. What only the game has goes into
-- the table, since svof has no number to send for it
function sk.serverprios_keepsvof(only)
  local read = sk.serverread
  if not sk.customserverprios() then return end

  local toserver, toaction = sk.serverprionames()
  for _, set in ipairs(serversets_compared(only)) do
    local numbers, made, auto = svo.serverprios[set], servermade(set), sk.autoserverprios(set)
    for entry, number in pairs(read.sets[set] or {}) do
      if not numbers[entry] and not made[entry] and not serverstackignored(entry) then
        -- svof's own 26 isn't the player's number: auto mode's is kept, as
        -- sk.serverprios_take does
        local name, stack = sk.serverentry(entry)
        local action = toaction[name]
        if number == 26 and not stack and action and serverkeeps26(action) then number = auto[action] or 26 end
        numbers[entry] = number
      end
    end
    -- what was sent stands for what the game listed, so only what differs goes
    serverprios_sendset(set, toserver, toaction)
  end
  serverprios_refreshoverridden(toserver, toaction)
  signals.saveconfig:emit()
  serverprios_checked(unpack(serversets_compared(only)))
  svo.echof("Sent Svof's serverside priorities to the game.")
end

-- a curingset's whole list was read. asked is why svof asked for it, or nil
-- when the player did
function sk.serverlist_read(set, asked)
  if asked == 'open' then sk.serverprios_opened(set) return end
  local read = sk.serverread
  if asked and read.asked then read.asked[set] = nil end
  if not sk.customserverprios() or not svofsets[set] then return end

  if asked == 'login' then
    -- what the game has, whatever svof makes of it
    sk.serverprios_sent[set] = {}
    for entry, number in pairs(read.sets[set]) do sk.serverprios_sent[set][entry] = number end

    -- the overrides that are on, so an entry they stop moving gets its number
    -- back
    sk.serverprios_lastmoved[set] = serverprios_moved(set, (sk.serverprionames()))
    read.logindiffs = read.logindiffs or {}
    read.logindiffs[set] = serverprios_compare(set)
    serverprios_compared(set, read.logindiffs[set][1])

    -- one the list can lack may not be at the 26 svof needs, and the list can't
    -- say. Sending it also has svof know to give it a number again later
    local _, toaction = sk.serverprionames()
    for name in pairs(serverunlisted) do
      if toaction[name] and not read.sets[set][name] and serverkeeps26(toaction[name]) then
        serverprios_sendentry(set, name, 26)
      end
    end
    if read.asked and not read.asked.normal and not read.asked.slowcuring then
      read.asked = nil
      if read.askedtimer then killTimer(read.askedtimer); read.askedtimer = nil end
      if next(read.logindiffs.normal) or next(read.logindiffs.slowcuring) then
        serverprios_showdiffs(read.logindiffs)
      end
      sk.serverprios_warnall()
    end
    return
  end

  local entries = {}
  for entry, number in pairs(read.sets[set]) do entries[entry] = number end
  sk.serverprios_sent[set] = {}
  sk.serverprios_take(set, entries, asked == 'switch')
  serverprios_checked(set)

  -- put at 26 what svof keeps there and the list had elsewhere: all of it
  -- after a reset, and little or nothing after auto mode's own numbers
  local toserver, toaction = sk.serverprionames()
  serverprios_refreshoverridden(toserver, toaction)
  -- and the tactical overrides that are on, which a reset or auto mode undid
  sk.serverprios_applymoves()

  if asked and read.asked and not read.asked.normal and not read.asked.slowcuring then
    read.asked = nil
    if read.askedtimer then killTimer(read.askedtimer); read.askedtimer = nil end
    signals.saveconfig:emit()

    if asked == 'switch' then
      svo.echof("Took your serverside priorities from the game: %d in the normal set and %d in the slowcuring "
        .."set. Svof leaves them as you set them, and only keeps at 26 what it cures itself or ignores.",
        serverprios_count('normal'), serverprios_count('slowcuring'))
    elseif asked == 'reset' then
      svo.echof("Your serverside priorities were reset, so Svof read them again and put back at 26 what it "
        .."cures itself or ignores.")
    end
  end

  -- once the lists svof asked for are all in
  if not (asked and read.asked) then
    sk.serverprios_warnall()
    sk.serverprios_offerrestore()
  end
end

-- the game confirmed a changed entry of a curingset. svof's own sends aren't
-- the player's edits, and neither is a 26 on an affliction svof keeps at 26:
-- that one is svof's too, confirmed after it stopped waiting
function sk.serverprios_confirmed(set, entry, number)
  if not sk.customserverprios() or not svofsets[set] then return end

  local numbers = svo.serverprios[set]
  if not numbers or not next(numbers) then return end

  local own = serverprios_unpend(set, entry, number)
  -- with more of svof's sends on the way, the game won't keep this number
  local settled = not sk.serverprios_pending[set][entry]
  if settled then sk.serverprios_sent[set][entry] = number end

  -- the player's edit, sent from svof (vset ... server), goes into the table
  -- once the game takes it
  local taken = false
  if own and sk.serverprios_edits[set][entry] == number then
    sk.serverprios_edits[set][entry] = nil
    numbers[entry] = number
    servermade(set)[entry] = nil
    svo.serverprios_save()
    svo.echof("%s is %d in the %s set.", entry, number, set)
    taken = true
  end

  local toserver, toaction = sk.serverprionames()
  local name, stack = sk.serverentry(entry)
  local action = toaction[name]
  local keeps26 = (action and serverkeeps26(action)) or (stack and serverstackignored(entry)) or false

  local edited = not own and not (keeps26 and number == 26)
  local moved = serverprios_moved(set, toserver)
  if edited then
    numbers[entry] = number
    -- the player gave a stack entry svof made a number of their own
    servermade(set)[entry] = nil
    svo.serverprios_save()
    -- the override's number for it can come from the player's new one
    moved = serverprios_moved(set, toserver)
    if moved[entry] then
      svo.echof("%s's serverside number is %d, and Svof keeps it at %d while %s.", entry, number, moved[entry],
        sk.serverslick[set] and entry == toserver.asthma and "autoslick has asthma first" or "a swap is on (pva, avs, pvd)")
    end
  end

  -- the game should have svof's 26, an override's number, or else the
  -- player's: an edit of something svof keeps at 26 goes back to 26, and an
  -- edit that crossed svof's own send gets the player's number back
  if settled then
    local want = serverprios_want(set, entry, toaction, moved)
    if want and want ~= number then serverprios_sendentry(set, entry, want) end
    -- the stack entries svof made for a plain entry follow its number
    if not stack then
      for made in pairs(servermade(set)) do
        local follows = sk.serverentry(made) == name and serverprios_want(set, made, toaction, moved)
        if follows then serverprios_sendentry(set, made, follows) end
      end
    end
  end
  -- an entry swapped with this one takes the player's new number
  if edited or taken then sk.serverprios_applymoves() end
  if edited then
    if action then
      if keeps26 and number ~= 26 then sk.serverprios_warnkept(action, entry, number) end
      sk.serverprios_checknocure(action, toserver)
    end
  elseif taken and action then
    -- an arrow or vset ... server can put it at 26 too
    sk.serverprios_checknocure(action, toserver)
  end
end

--[[ the player's own defence numbers ]]

-- In custom mode the server's defence numbers are the player's too, one set
-- of them for each defence mode, in svo.serverprios.defences[mode] by the
-- game's name. What is on the server's list stays svof's: keepup and defup
-- decide it, as in auto mode. A defence with no number of the player's in
-- the mode has auto's, its place in svof's lists, so a new mode needs none.
-- Both curingsets get the player's same numbers; auto's places are each
-- curingset's own, and can differ

local servernormalbalances = {'herb', 'smoke', 'salve', 'sip', 'purgative', 'physical', 'moss', 'misc'}

-- what svof sent for each defence of each curingset that the game hasn't
-- confirmed yet, as for afflictions. A reset is confirmed as 0
sk.serverdefs_pending = sk.serverdefs_pending or {normal = {}, slowcuring = {}}

-- the name the game confirms a defence by
local function serverdefname(action)
  local name = svo.dict[action].gamename or action
  return sk.serverlistnames[name] or name
end

-- the player gave a defence another number since a list was told to differ on
-- it, so keeping the game's numbers mustn't undo that (sk.serverdefs_keepgame)
local function serverdefs_untell(name)
  for _, told in pairs(sk.serverread.deftold or {}) do told[name] = nil end
end

-- a defence action's balances with the defence on them
local function serverdefbalances(action)
  local balances = {}
  for balance, data in pairs(svo.dict[action] or {}) do
    if type(data) == 'table' and data.def then balances[#balances+1] = balance end
  end
  return balances
end

-- whether the server can keep a defence action up: a balance with the defence
-- on it that isn't undeffable in game (sk.splitdefs)
local function serverdefdeffable(action)
  for _, balance in ipairs(serverdefbalances(action)) do
    if not svo.dict[action][balance].undeffable then return true end
  end
  return false
end

-- the defence action the game's name stands for. Two can share it: a
-- Sentinel's or Druid's frost is the game's temperance, and so is the
-- temperance morph, which the server can't keep up. The one the server can
-- keep up has it, and else the first by name, so it doesn't depend on the
-- order pairs takes
local function serverdefaction(name)
  local found, deffable
  for action, entry in pairs(svo.dict) do
    if type(entry) == 'table' and serverdefbalances(action)[1] and serverdefname(action) == name then
      local can = serverdefdeffable(action)
      if not found or (can and not deffable) or (can == deffable and action < found) then
        found, deffable = action, can
      end
    end
  end
  return found
end

-- whether svof puts a defence on the server's list now, by the rule the sync
-- uses (sk.splitdefs)
local function serverdefonlist(action)
  local balance = serverdefbalances(action)[1]
  if not balance or svo.dict[action][balance].undeffable then return false end
  local mode = defs.mode
  local wanted = (sys.deffing and defdefup[mode] and defdefup[mode][action])
    or (not sys.deffing and defkeepup[mode] and defkeepup[mode][action])
  return (wanted and not sk.shouldignoreserverside(action)) and true or false
end

local function servermodenumbers(mode)
  svo.serverprios.defences = svo.serverprios.defences or {}
  svo.serverprios.defences[mode] = svo.serverprios.defences[mode] or {}
  return svo.serverprios.defences[mode]
end

-- the player's number for a defence action in the mode in use, or nil
function sk.serverdefs_number(action)
  local numbers = svo.serverprios.defences and svo.serverprios.defences[defs.mode]
  return numbers and svo.dict[action] and numbers[serverdefname(action)] or nil
end

-- the sync is sending a defence its number, or 0 for a reset
function sk.serverdefs_sending(gamename, number, slow)
  -- only custom mode reads the confirmations, so in auto mode nothing would
  -- ever unpend it
  if not sk.customserverprios() then return end
  local name = sk.serverlistnames[gamename] or gamename
  -- a defence on two balances is sent for each, and the same number already
  -- waiting this tick goes out only once, so it's confirmed only once
  local queue = slow and sk.defqueueslow or sk.defqueue
  local prio = gamename .. " " .. (number == 0 and "reset" or number)
  if table.contains(queue, " "..prio) then return end
  serverprios_pend(slow and 'slowcuring' or 'normal', name, number, sk.serverdefs_pending)
end

-- the numbers svof expects on a curingset's defence list now: {name = number}
-- for each defence it puts there, the player's number or auto's. Auto's is
-- the defence's place in that curingset's lists, as sk.serverdefs_sendall
-- sends it, so it can differ between the two. set is 'normal' or
-- 'slowcuring', normal if not given. The third table has every number the
-- game can have for each name, {name = {[number] = true}}: a defence on two
-- balances with no number of the player's is sent its place on each, in no
-- fixed order, and the game keeps whichever lands last, so either will do.
-- With auto, the numbers are auto's whatever the mode
function sk.serverdefs_expected(set, auto)
  local expected, actions, places = {}, {}, {}
  local custom = not auto and sk.customserverprios()
  local slowlists = set == 'slowcuring' and sk.splitbals(svo.prio.getsortedlist('slowcuring'))
  for _, balance in ipairs(servernormalbalances) do
    local list
    if slowlists then list = slowlists[balance] else list = svo.prio.getsortedlist(balance) end
    local _, defslist = sk.splitdefs(balance, list or {})
    for index, action in pairs(defslist) do
      local name = serverdefname(action)
      local number = custom and sk.serverdefs_number(action) or (index > 25 and 25 or index)
      expected[name], actions[name] = number, action
      places[name] = places[name] or {}
      places[name][number] = true
    end
  end
  return expected, actions, places
end

-- sends every defence on the server's list the number it should have, in both
-- curingsets, where it differs from what was sent: after a switch of
-- defence mode, or the player's numbers changing
function sk.serverdefs_sendall()
  if not conf.serverside or svo.logging_in then return end

  for _, balance in ipairs(servernormalbalances) do
    sk.priochangecache[balance] = sk.priochangecache[balance] or {}
    local _, defslist = sk.splitdefs(balance, svo.prio.getsortedlist(balance))
    local rdefs = {}
    for index, action in pairs(defslist) do rdefs[action] = index end
    for action in pairs(rdefs) do sk.sendpriorityswitch(action, balance, {}, rdefs, sk.priochangecache[balance], false) end
  end

  sk.priochangecache.slowcuring = sk.priochangecache.slowcuring or {}
  for balance, list in pairs(sk.splitbals(svo.prio.getsortedlist('slowcuring'))) do
    sk.priochangecache.slowcuring[balance] = sk.priochangecache.slowcuring[balance] or {}
    local _, defslist = sk.splitdefs(balance, list)
    local rdefs = {}
    for index, action in pairs(defslist) do rdefs[action] = index end
    for action in pairs(rdefs) do
      sk.sendpriorityswitch(action, balance, {}, rdefs, sk.priochangecache.slowcuring[balance], true)
    end
  end
end

-- forgets what the sync sent a defence, so the next sendall sends it again
local function serverdefs_forget(action)
  for _, balance in ipairs(serverdefbalances(action)) do
    if sk.priochangecache[balance] then sk.priochangecache[balance][action] = nil end
    if sk.priochangecache.slowcuring and sk.priochangecache.slowcuring[balance] then
      sk.priochangecache.slowcuring[balance][action] = nil
    end
  end
end

-- records that a curingset has this number for a defence, as if the sync had
-- sent it there, so the next sendall sends it to that curingset only if it
-- differs
local function serverdefs_record(set, action, number)
  if set == 'slowcuring' then sk.priochangecache.slowcuring = sk.priochangecache.slowcuring or {} end
  local root = set == 'slowcuring' and sk.priochangecache.slowcuring or sk.priochangecache
  for _, balance in ipairs(serverdefbalances(action)) do
    root[balance] = root[balance] or {}
    root[balance][action] = number
  end
end

-- takes a defence off the server's list in both curingsets
local function serverdefs_takeoff(action)
  local gamename = svo.dict[action].gamename or action
  for _, slow in ipairs({false, true}) do
    sk.serverdefs_sending(gamename, 0, slow)
    svo.sendcuringprio(gamename .. " reset", 'defence', slow)
  end
  serverdefs_forget(action)
end

local function serverdefs_vkeeplink(action)
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("vkeep "..action, 'svo.defs.keepup("'..action..'", true, nil, true)', "Keep "..action.." up in "..defs.mode.." mode", true)
  setUnderline(false)
end

-- svof's own send of a defence to a curingset was confirmed with none of its
-- sends left on the way, so the game keeps this number. An edit in game that
-- crossed svof's send, or a spam-limit resend of an older send landing after
-- the edit, leaves svof's old number there: it gets the one svof keeps back.
-- What svof keeps is what the sync last sent, or the player's number an edit
-- took (sk.serverdefs_confirmed), for each of the defence's balances in this
-- curingset. A defence on two balances is sent its place on each and the
-- game keeps the last, so either will do, or the two would undo each other
local function serverdefs_settled(set, name, number)
  local action = serverdefaction(name)
  if not action then return end
  local slow = set == 'slowcuring'

  if not serverdefonlist(action) then
    if number ~= 0 then
      local gamename = svo.dict[action].gamename or action
      sk.serverdefs_sending(gamename, 0, slow)
      svo.sendcuringprio(gamename .. " reset", 'defence', slow)
    end
    return
  end

  local root = slow and sk.priochangecache.slowcuring or sk.priochangecache
  local caches = {}
  for _, balance in ipairs(serverdefbalances(action)) do
    if root and root[balance] then caches[#caches+1] = root[balance] end
  end
  for _, cache in ipairs(caches) do
    if cache[action] == number then return end
  end
  -- the sync sends where its record differs, so this curingset alone
  for _, cache in ipairs(caches) do cache[action] = nil end
  sk.serverdefs_sendall()
end

-- the game confirmed a defence's number in a curingset
function sk.serverdefs_confirmed(set, name, number)
  if not sk.customserverprios() or not svofsets[set] then return end
  if serverprios_unpend(set, name, number, sk.serverdefs_pending) then
    if not sk.serverdefs_pending[set][name] then serverdefs_settled(set, name, number) end
    return
  end

  local action = serverdefaction(name)
  if not action then return end
  local onlist = serverdefonlist(action)
  -- the sync's record of it no longer holds, whichever way this goes
  serverdefs_forget(action)

  if number == 0 then
    -- taken off in game: keepup decides what is on the list. The game no
    -- longer has it in this curingset
    if onlist then
      sk.serverdefs_sendall()
      svo.echofn("%s is on your keepup in %s mode, so Svof put it back on the server's list. To take it off, use ",
        action, defs.mode)
      setFgColor(unpack(svo.getDefaultColorNums))
      setUnderline(true)
      echoLink("vkeep "..action, 'svo.defs.keepup("'..action..'", false, nil, true)', "Stop keeping "..action.." up", true)
      setUnderline(false)
      echo(".\n")
    end
    return
  end

  servermodenumbers(defs.mode)[name] = number
  serverdefs_untell(name)
  signals.saveconfig:emit()
  if onlist then
    -- the other curingset gets the same number
    serverdefs_record(set, action, number)
    sk.serverdefs_sendall()
    svo.echof("%s is %d in %s mode.", action, number, defs.mode)
  else
    serverdefs_takeoff(action)
    svo.echofn("%s is %d in %s mode, but it isn't on your keepup there, so Svof took it back off the server's "
      .."list. To keep it up, use ", action, number, defs.mode)
    serverdefs_vkeeplink(action)
    echo(".\n")
  end
end

-- where the game's defence list of a curingset differs from what svof expects
-- of it, by name: {name, the game's number, svof's}, nil for one that isn't
-- there. Any of a defence's places will do
local function serverdefs_compare(set, listed)
  local expected, _, places = sk.serverdefs_expected(set)
  local diffs = {}
  for name, number in pairs(listed) do
    if not (places[name] and places[name][number]) then diffs[#diffs+1] = {name, number, expected[name]} end
  end
  for name, number in pairs(expected) do
    if not listed[name] then diffs[#diffs+1] = {name, nil, number} end
  end
  table.sort(diffs, function(a, b) return a[1] < b[1] end)
  return diffs
end

-- takes the numbers on a curingset's defence list that aren't svof's into
-- the mode's, as the player's for both curingsets. actions has the defence
-- action of each name to take, and places the numbers svof has for each,
-- {name = {[number] = true}}: a number that is one of them is svof's, and
-- the name keeps what it has or, with clear, has no number of the player's.
-- skip has names to leave alone. With record, the list was just read, so the
-- curingset read has what it takes: for a defence svof keeps on the server's
-- list, the sync's record of that curingset says so, and the next sendall
-- sends it to the other curingset alone. A list read a while ago is no
-- record of what the game has now. Returns whether a number was taken, and
-- how many of the listed names were gone through
local function serverdefs_takelisted(set, listed, actions, places, skip, clear, record)
  local numbers = servermodenumbers(defs.mode)
  local took, count = false, 0
  for name, number in pairs(listed) do
    local action = actions[name]
    if action and not (skip and skip[name]) then
      count = count + 1
      if places[name] and places[name][number] then
        if clear then numbers[name] = nil end
      else
        numbers[name], took = number, true
        if record and serverdefonlist(action) then serverdefs_record(set, action, number) end
      end
    end
  end
  return took, count
end

-- says where the game's defence list differs, and offers either side's. The
-- links are for the defence mode in use now
local function serverdefs_showdiffs(set, diffs)
  -- the game's number for each, or false for none, by curingset
  local read, told = sk.serverread, {}
  for _, diff in ipairs(diffs) do told[diff[1]] = diff[2] or false end
  read.deftold = read.deftold or {}
  read.deftold[set] = told
  svo.echof(serverdiffs_colour .. "Warning: your serverside defences in the game aren't the ones Svof has for %s mode:",
    defs.mode)
  for _, diff in ipairs(diffs) do
    if not diff[2] then
      svo.echof(serverdiffs_colour .. "  %s isn't on the game's list, and Svof keeps it up at %d.", diff[1], diff[3])
    elseif not diff[3] then
      svo.echof(serverdiffs_colour .. "  %s is on the game's list at %d, and isn't on your keepup.", diff[1], diff[2])
    else
      svo.echof(serverdiffs_colour .. "  %s is %d in the game and %d in Svof.", diff[1], diff[2], diff[3])
    end
  end
  svo.echofn("Keep ")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("the game's numbers", ('svo.sk.serverdefs_keepgame("%s", %q)'):format(set, defs.mode),
    "Take the game's defence numbers into Svof", true)
  setUnderline(false)
  echo(", or send ")
  setUnderline(true)
  echoLink("Svof's", ('svo.sk.serverdefs_keepsvof("%s", %q)'):format(set, defs.mode),
    "Send Svof's defences to the game", true)
  setUnderline(false)
  echo(". Your keepup decides which defences are on the list either way.\n")
end

-- whether a link of serverdefs_showdiffs is for another defence mode than the
-- one in use, which its numbers would go into
local function serverdefs_othermode(mode)
  if not mode or mode == defs.mode then return false end
  svo.echof("That was for %s mode, and you're in %s mode, so nothing changed.", mode, defs.mode)
  return true
end

-- a defence list was read. asked is why svof asked for it, or nil when the
-- player did
function sk.serverdefs_read(set, asked)
  if not svofsets[set] then return end
  -- what an older list was told to differ on is settled, or is told again
  if sk.serverread.deftold then sk.serverread.deftold[set] = nil end
  if asked == 'open' then sk.serverdefs_opened(set) return end
  if not sk.customserverprios() then return end
  local listed = sk.serverread.defsets[set]

  if asked == 'switch' then
    serverprios_checked('defences')
    -- auto mode's numbers, or the player's from before, are where custom
    -- starts. Only this curingset's list is read, and auto's places can
    -- differ between the two: a number that is one of auto's places here is
    -- auto's, so the defence has none of the player's and each curingset
    -- keeps its own places. Any other number is the player's, for both, so
    -- the sync sends it to the curingset that wasn't read. Keepup decides
    -- what is on the list: a defence svof doesn't keep there keeps its
    -- number for later and comes off, as after the login check
    local _, _, autoplaces = sk.serverdefs_expected(set, true)
    local actions = {}
    for name in pairs(listed) do actions[name] = serverdefaction(name) end
    local _, count = serverdefs_takelisted(set, listed, actions, autoplaces, nil, true, true)
    for _, action in pairs(actions) do
      if not serverdefonlist(action) then serverdefs_takeoff(action) end
    end
    signals.saveconfig:emit()
    sk.serverdefs_sendall()
    svo.echof("Took your serverside defence numbers for %s mode from the game: %d defences. Your other modes "
      .."start from Svof's own order.", defs.mode, count)
    return
  end

  if asked == 'login' then
    local diffs = serverdefs_compare(set, listed)
    serverprios_compared('defences', diffs[1])
    if diffs[1] then serverdefs_showdiffs(set, diffs) end
    return
  end

  -- a list the player asked for: the numbers of what svof keeps on it. One
  -- svof has a send of on its way isn't the player's: the game has yet to
  -- take it, as for an affliction's (sk.serverprios_take). Any of a
  -- defence's places is svof's. A number taken is the player's for both,
  -- so the sync sends it to the curingset that wasn't read
  local _, actions, places = sk.serverdefs_expected(set)
  if serverdefs_takelisted(set, listed, actions, places, sk.serverdefs_pending[set], nil, true) then
    signals.saveconfig:emit()
    sk.serverdefs_sendall()
  end
  -- what isn't taken can still differ, such as a defence not on keepup
  if not serverdefs_compare(set, listed)[1] then serverprios_checked('defences') end
end

-- after a comparison: the game's numbers that were told as different go into
-- the mode's, and keepup puts the list right. Only this curingset's list was
-- read, as for the switch (sk.serverdefs_read): a number svof expects here
-- is the player's own already, or one of auto's places in this curingset,
-- which the other can't share, so it stays as it is. Any other number is
-- the player's, for both. The list was read a while ago, and since then the
-- player can have changed a number in game and svof can have sent a defence
-- its own, so both curingsets are sent what
-- differs from the sync's record, the one read too
function sk.serverdefs_keepgame(set, mode)
  local listed = sk.serverread.defsets and sk.serverread.defsets[set]
  if not listed or not sk.customserverprios() or serverdefs_othermode(mode) then return end
  local _, actions, places = sk.serverdefs_expected(set)
  local told = {}
  for name, number in pairs(sk.serverread.deftold and sk.serverread.deftold[set] or {}) do
    if number then told[name] = number end
  end
  serverdefs_takelisted(set, told, actions, places)
  signals.saveconfig:emit()
  sk.serverdefs_keepsvof(set, mode, true)
  svo.echof("Kept the game's defence numbers for %s mode.", defs.mode)
end

-- after a comparison: the game gets svof's defences and numbers
function sk.serverdefs_keepsvof(set, mode, quiet)
  local listed = sk.serverread.defsets and sk.serverread.defsets[set]
  if not listed or not sk.customserverprios() or serverdefs_othermode(mode) then return end
  serverprios_checked('defences')
  local expected, actions, places = sk.serverdefs_expected(set)
  for name in pairs(listed) do
    local action = serverdefaction(name)
    if action and not expected[name] then serverdefs_takeoff(action) end
  end
  -- any of a defence's places is svof's
  for name in pairs(expected) do
    if not (listed[name] and places[name][listed[name]]) then serverdefs_forget(actions[name]) end
  end
  sk.serverdefs_sendall()
  if not quiet then svo.echof("Sent Svof's defences for %s mode to the game.", defs.mode) end
end

-- the defence action a word a player types names, by svof's name or the
-- game's. svof's name comes first when the server can keep that defence up;
-- else the game's name, which prefers the one it can: a Sentinel's or
-- Druid's temperance is frost, not the morph
local function serverdefword(word)
  local own = svo.dict[word] and serverdefbalances(word)[1] and word
  if own and serverdefdeffable(own) then return own end
  return serverdefaction(word) or own
end

-- vset <defence> [defence] <number> server
function sk.serverdefs_vset(word, number)
  if not conf.serverside then svo.echof("Can't set that serverside defence number: serverside is off (tn serverside).") return end
  if not sk.customserverprios() then
    svo.echof("Can't set that serverside defence number: in auto mode, Svof works out the server's numbers from "
      .."its own lists. To set them yourself, use vconfig serverprios custom.")
    return
  end
  local action = serverdefword(word)
  if not action then svo.echof("Can't set that serverside defence number: %s isn't a defence Svof knows.", tostring(word)) return end
  number = tonumber(number)
  if not number or number < 1 or number > 25 then
    svo.echof("Can't set that serverside defence number: use a number from 1 to 25.")
    return
  end

  servermodenumbers(defs.mode)[serverdefname(action)] = number
  serverdefs_untell(serverdefname(action))
  svo.serverprios_save()
  if serverdefonlist(action) then
    sk.serverdefs_sendall()
    svo.echof("%s is %d in %s mode.", action, number, defs.mode)
  else
    svo.echofn("%s is %d in %s mode. It isn't on your keepup there, so the server doesn't keep it up: ", action,
      number, defs.mode)
    serverdefs_vkeeplink(action)
    echo(".\n")
  end
end

-- the arrows of an item in a list of the server's: they move number up or down
-- by one, up being towards 1, and most being the highest it goes. code gives
-- what an arrow runs, from the new number
local function serverlist_arrows(name, number, most, code)
  if number > 1 then
    setFgColor(255, 147, 107)
    echoLink("^^", code(number - 1), "Move "..name.." up to "..(number - 1), true)
  else
    echo("  ")
  end
  if number < most then
    setFgColor(148, 148, 255)
    echoLink("vv", code(number + 1), "Move "..name.." down to "..(number + 1), true)
  else
    echo("  ")
  end
  setFgColor(112, 112, 112)
  echo(" ")
end

-- after a click on an arrow, how many numbers an affliction list shows either
-- side of the one its entry is on, and how many lines a defence list does
local serverlist_around, serverdeflist_around = 3, 6

-- how many characters fit on a line of the main window: a GUI can leave it
-- narrower than screenwidth, and Mudlet then breaks the line or cuts it off
local function serverlist_width()
  local width = conf.screenwidth or 100
  for _, measure in ipairs({getColumnCount or false, getWindowWrap or false}) do
    local columns = measure and tonumber((measure("main")))
    if columns and columns > 0 then width = math.min(width, columns) end
  end
  return width
end

-- prints afflictions as CURING PRIORITY LIST does: each number and what is on
-- it, by name, but in columns. levels is {[number] = items}, and each item
-- has a name and may have a mark, why it is where it is. One with own, the
-- player's number for it, has arrows that move that number, and code for them.
-- near, when given, is the number the list is cut down to the surroundings of
local function serverlist_print(levels, near)
  local first, last = 1, 26
  if near then
    first, last = math.max(first, near - serverlist_around), math.min(last, near + serverlist_around)
  end

  local arrows = false
  for _, here in pairs(levels) do
    for _, item in ipairs(here) do
      if item.own then arrows = true end
    end
  end

  -- the least a column takes: the arrows, a name of 16, and a space
  local least = (arrows and 5 or 0) + 17
  -- 6 is the number at the start of a line. The last column needs no space
  -- after it
  local room = serverlist_width() - 6 + 1
  local columns = math.max(1, math.floor(room / least))
  local wide = math.max(least, math.floor(room / columns))

  for number = first, last do
    local here = levels[number] or {}
    table.sort(here, function(x, y) return x.name < y.name end)
    setFgColor(unpack(svo.getDefaultColorNums))
    echo(string.format("  %2d: ", number))
    setFgColor(112, 112, 112)
    -- the columns taken on this line, and how far the text has got
    local taken, at = 0, 0
    for _, item in ipairs(here) do
      local text = item.name .. (item.mark and " (" .. item.mark .. ")" or "")
      -- 5 is the arrows and the space after them
      local length = (arrows and 5 or 0) + #text
      -- one too long for its column takes the next ones too
      local takes = math.min(columns, math.ceil((length + 1) / wide))
      if taken + takes > columns then
        echo("\n      ")
        taken, at = 0, 0
      end
      echo(string.rep(" ", taken * wide - at))
      if item.own then
        serverlist_arrows(item.name, item.own, 26, item.code)
      elseif arrows then
        echo("     ")
      end
      echo(text)
      at = taken * wide + length
      taken = taken + takes
    end
    echo("\n")
  end
  resetFormat()
end

-- the link to the whole list, over one cut down to what moved
local function serverlist_wholelink(code)
  svo.echofn("(")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("...", code, "Click to view the full list", true)
  setUnderline(false)
  echo(")\n")
end

-- under a whole list: reads it from the game again
local function serverlist_refreshlink(code)
  svo.echofn("Changed something outside Svof? ")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("Refresh from game", [[echo("\n") ]] .. code, "Read the list from the game again", true)
  setUnderline(false)
  echo(".\n")
end

-- opening a list asks the game for it first, and draws it once it is read
-- (sk.serverprios_opened, sk.serverdefs_opened). The game lists the curingset
-- in use, so another is switched to and back from. key is the curingset, or
-- 'defences', whose list is of set. Until the game answers or 15 seconds
-- pass, the next such list, whole or cut short, is svof's: taken for one the player asked for,
-- its numbers would go into the table. After 5 of them show draws the list
-- from what svof has
local function serverlist_open(key, set, command, show)
  local read = sk.serverread
  read.opening = read.opening or {}
  local opening = read.opening[key]
  local function own()
    echo'\n' svo.echof("The game hasn't answered yet, so this is what Svof has:")
    show()
  end
  if opening then
    if opening.late then own() end
    return
  end

  -- a curingset of the player's own stays in use, and while another list is
  -- on its way the game is only passing through the one it lists
  if read.active and not svofsets[read.active] then
    read.openback = read.active
  elseif not next(read.opening) then
    read.openback = nil
  end
  svo.echof("Reading the list from the game...")

  opening = {}
  read.opening[key] = opening
  opening.timer = tempTimer(5, function()
    opening.late = true
    opening.timer = tempTimer(10, function() read.opening[key] = nil end)
    own()
  end)

  local back = read.openback or (sys.sync and 'slowcuring' or 'normal')
  local commands = {}
  if set ~= back or read.active ~= set then commands[1] = "curingset switch " .. set end
  commands[#commands+1] = command
  if set ~= back then commands[#commands+1] = "curingset switch " .. back end
  commands[#commands+1] = false
  -- in slow curing these aren't the player's own, which pause curing
  if sys.sync then sk.gnomes_are_working = true end
  sendAll(unpack(commands))
  if sys.sync then sk.gnomes_are_working = false end
end

-- hiding the game's list leaves the cursor at the end of the line before it,
-- and a defence list ends at the prompt, so what is drawn starts a new line
local function serverlist_opened(key)
  echo'\n'
  local opening = sk.serverread.opening and sk.serverread.opening[key]
  if not opening then return end
  killTimer(opening.timer)
  sk.serverread.opening[key] = nil
end

-- something landed in a list svof was reading to show it. key is as in
-- serverlist_open
function sk.serverlist_cutshort(key)
  serverlist_opened(key)
  svo.echof("Something cut the game's list short, so this is what Svof has:")
  if key == 'defences' then sk.serverdefs_show() else sk.serverprios_show(key) end
end

-- the entries of a list the game has just given that lack the last number svof
-- has for them on its way, sorted: {name, number}, 0 for a defence svof took
-- off. The game changes a number as soon as it gets it and answers in order,
-- so these hadn't reached it: they wait their turn (sk.sendpendingprios), or
-- were refused and go again. So they aren't told as different
local function serverlist_unsent(pending, listed)
  local sending = {}
  for name, records in pairs(pending) do
    local number = records[#records].number
    if number ~= (listed[name] or 0) then sending[#sending+1] = {name, number} end
  end
  table.sort(sending, function(a, b) return a[1] < b[1] end)
  return sending
end

-- says what serverlist_unsent found
local function serverlist_showsending(sending)
  if not sending[1] then return end
  local names = {}
  for _, entry in ipairs(sending) do
    names[#names+1] = entry[2] == 0 and entry[1] .. " (off the list)" or ("%s (%d)"):format(entry[1], entry[2])
  end
  svo.echof("Svof is still sending the game %s. Refresh in a few seconds to check.",
    #names > 10 and #names .. " numbers" or svo.concatand(names))
end

-- vp serverdefs, and vshow's link: reads the defence list of svof's curingset
-- in use, as the login check does, and shows it. Auto mode works its own out
function sk.serverdefs_open()
  if not sk.customserverprios() then sk.serverdefs_show() return end
  serverlist_open('defences', sys.sync and 'slowcuring' or 'normal', "curing priority defence list",
    sk.serverdefs_show)
end

-- the defence list svof asked for to show it was read
function sk.serverdefs_opened(set)
  serverlist_opened('defences')
  if not sk.customserverprios() then sk.serverdefs_show() return end

  -- a send the game never answered
  local pending = sk.serverdefs_pending[set]
  for name in pairs(pending) do
    if not serverprios_onway(set, name, sk.serverdefs_pending) then pending[name] = nil end
  end

  -- what is on its way isn't the game's last word
  local diffs = {}
  for _, diff in ipairs(serverdefs_compare(set, sk.serverread.defsets[set])) do
    if not pending[diff[1]] then diffs[#diffs+1] = diff end
  end
  diffs.sending = serverlist_unsent(pending, sk.serverread.defsets[set])
  sk.serverdefs_show(nil, diffs, set)
end

-- the number a list shows for one that differs in the game, and its mark.
-- diff is {name, the game's number, svof's}, and number what it shows else
local function serverlist_differs(diff, number)
  if not diff[2] then return number, "not in the game" end
  return diff[2], diff[3] and "Svof has " .. diff[3] or "not in Svof"
end

-- vp serverdefs: the defence numbers of the mode in use, as CURING PRIORITY
-- DEFENCE LIST prints them, a line for each defence, but in order. In custom
-- mode each has arrows. around, a defence's name in the game, cuts the list
-- down to its surroundings. diffs, from serverdefs_compare, is where the
-- list the game has just given for the curingset set differs, and those show
-- the game's numbers. diffs.sending is what serverlist_unsent found
function sk.serverdefs_show(around, diffs, set)
  local custom = sk.customserverprios()
  set = set or (sys.sync and 'slowcuring' or 'normal')
  local own, actions = sk.serverdefs_expected(set)
  local expected, marks = {}, {}
  for name, number in pairs(own) do expected[name] = number end
  for _, diff in ipairs(diffs or {}) do
    expected[diff[1]], marks[diff[1]] = serverlist_differs(diff, diff[3])
  end
  for _, entry in ipairs(diffs and diffs.sending or {}) do marks[entry[1]] = "sending" end
  local names, longest = {}, 0
  for name in pairs(expected) do
    names[#names+1] = name
    longest = math.max(longest, #name)
  end
  table.sort(names, function(a, b)
    return expected[a] < expected[b] or (expected[a] == expected[b] and a < b)
  end)
  local near
  for i, name in ipairs(names) do
    if name == around then near = i end
  end

  if custom then
    svo.echof("Your serverside defence numbers in %s mode, for what your keepup puts on the server's list:", defs.mode)
  else
    svo.echof("The serverside defence numbers Svof works out from its own lists in %s mode:", defs.mode)
  end
  if near then serverlist_wholelink('svo.sk.serverdefs_show()') end
  setFgColor(112, 112, 112)
  for i, name in ipairs(names) do
    if not near or math.abs(i - near) <= serverdeflist_around then
      local number = expected[name]
      echo("  ")
      if custom then
        if own[name] then
          serverlist_arrows(name, own[name], 25, function(to)
            -- %q quotes a mode's name whatever the player put in it
            return ('svo.sk.serverdefs_arrow("%s", %d, %q)'):format(name, to, defs.mode)
          end)
        else
          echo("     ")
        end
      end
      echo(string.format("%-"..longest.."s : %d", name, number))
      if marks[name] then
        echo(" (" .. marks[name] .. ")")
      elseif custom and not sk.serverdefs_number(actions[name]) then
        echo(" (Svof's order)")
      end
      echo("\n")
    end
  end
  resetFormat()

  if near then
    svo.showprompt()
    return
  end
  if custom then
    local off = {}
    for name, number in pairs(svo.serverprios.defences and svo.serverprios.defences[defs.mode] or {}) do
      if not expected[name] then off[#off+1] = ("%s (%d)"):format(name, number) end
    end
    table.sort(off)
    if off[1] then svo.echof("Off your keepup, so not on the server's list: %s.", table.concat(off, ", ")) end
    svo.echof("To change one, click its arrows, or use vset <defence> <number> server.")
    if diffs then serverlist_showsending(diffs.sending) end
    serverlist_refreshlink('svo.sk.serverdefs_open()')
    -- neither side can be kept for one svof doesn't know
    local known = {}
    for _, diff in ipairs(diffs or {}) do
      if serverdefaction(diff[1]) then known[#known+1] = diff end
    end
    if known[1] then
      -- as with the affliction numbers, before leaving custom
      serverprios_compared('defences', true)
      serverdefs_showdiffs(set, known)
    end
  else
    svo.echof("To set these yourself, use vconfig serverprios custom.")
  end
  svo.showprompt()
end

-- an arrow of vp serverdefs: sets the defence's number as vset ... server
-- does, and shows the list again around it, or all of it when the defence
-- isn't on it any more. mode is the defence mode the list was printed in,
-- which can be a while ago
function sk.serverdefs_arrow(name, number, mode)
  if sk.customserverprios() and mode ~= defs.mode then
    svo.echof("Can't set that serverside defence number: that list was for %s mode, and you're in %s mode. Use "
      .."this one:", mode, defs.mode)
  else
    sk.serverdefs_vset(serverdefaction(name) or name, number)
  end
  if sk.customserverprios() then sk.serverdefs_show(name) end
end

-- vcreate, vcopy, vrename and vdelete defmode: the mode's numbers go with it.
-- A new mode has none, so it has Svof's order
function sk.serverdefs_modechanged(what, mode, other)
  local all = svo.serverprios.defences
  if not all then return end
  if what == 'copy' then
    all[other] = all[mode] and svo.deepcopy(all[mode]) or nil
  elseif what == 'rename' then
    all[other], all[mode] = all[mode], all[other]
  elseif what == 'delete' then
    all[mode] = nil
  end
  signals.saveconfig:emit()
end

-- a switch of defence mode sends the numbers that differ between the modes
signals["svo switched defence mode"]:connect(function()
  if sk.customserverprios() then sk.serverdefs_sendall() end
end, "custom server defence numbers for the new mode")

-- a defup change while deffing up reaches the server at once, in both modes
signals["svo defup changed"]:connect(function(mode)
  if conf.serverside and sys.deffing and mode == defs.mode then sk.handleserversideswitch() end
end, "send defup changes to the server while deffing up")

--[[ svof's list commands with server as the last word ]]

-- the player's edits sent from svof, for each curingset, until the game
-- confirms them: only a confirmed number goes into the table. Kept across a
-- class change, as the pending sends are
sk.serverprios_edits = sk.serverprios_edits or {normal = {}, slowcuring = {}}

-- the number the game should have for an affliction action's plain entry in
-- a curingset, for the ss aff column of vp. nil when svof has no number
function sk.serverprios_number(action, set)
  if not sk.customserverprios() then return end
  local numbers = svo.serverprios[set]
  if not numbers or not next(numbers) then return end
  local toserver, toaction = sk.serverprionames()
  local name = toserver[action]
  return name and serverprios_want(set, name, toaction, serverprios_moved(set, toserver)) or nil
end

-- why a server edit can't happen, or nil when it can
local function serverprios_cantedit(set)
  if not conf.serverside then return "serverside is off (tn serverside)" end
  if not sk.customserverprios() then
    return "in auto mode, Svof works out the server's numbers from its own lists. To set them yourself, use "
      .."vconfig serverprios custom"
  end
  if not next(svo.serverprios[set] or {}) then
    return "Svof doesn't have your serverside priorities yet. Use vconfig serverprios custom to read them"
  end
end

-- a word a player types for an affliction, svof's name or the game's, with
-- a stack count at the end for a stack entry: the entry as the game's list
-- names it, or nil and why not
local function serverprios_resolve(word, set)
  local toserver, toaction = sk.serverprionames()
  local numbers = svo.serverprios[set]
  local base, stack = tostring(word):match("^(%a[%a_]-)(%d+)$")
  if not base then base = tostring(word) end

  local name = toserver[base] or base
  if not (numbers[name] or serverunlisted[name]) then
    return nil, ("the game's priority list has no %s"):format(base)
  end
  if not stack then return name end

  stack = tonumber(stack)
  local action = toaction[name]
  if not (action and svo.dict[action] and svo.dict[action].count ~= nil) then
    return nil, ("Svof doesn't count stacks of %s, and the game would set its plain entry instead"):format(name)
  end
  if stack < 2 then return name end
  local most = sk.serverread.maxstacks[name]
  if most and stack > most then return nil, ("%s can only have up to %d stacks"):format(name, most) end
  return name .. "(" .. stack .. ")"
end

-- the player's number for an entry: the table's, or for a stack entry svof
-- made, its plain entry's
local function serverprios_own(set, entry)
  local numbers = svo.serverprios[set]
  if numbers[entry] then return numbers[entry] end
  local name, stack = sk.serverentry(entry)
  if stack then return numbers[name] end
end

-- the number the player gave an entry from svof that the game hasn't taken
-- yet, or nil. One the game never answers stops waiting as the send does
local function serverprios_waiting(set, entry)
  local number = sk.serverprios_edits[set][entry]
  if not number then return end
  for _, record in ipairs(sk.serverprios_pending[set][entry] or {}) do
    if record.number == number and getEpoch() - record.at <= serverpending_life then return number end
  end
end

-- one edit of the player's from svof. It goes into the table when the game
-- confirms it, or at once when an override holds the entry elsewhere, or the
-- game already has the number
local function serverprios_edit(set, entry, number)
  local toserver, toaction = sk.serverprionames()
  local numbers = svo.serverprios[set]
  local old = numbers[entry]
  numbers[entry] = number
  local want = serverprios_want(set, entry, toaction, serverprios_moved(set, toserver))
  numbers[entry] = old

  -- the number was sent, but the game hasn't said it has it
  local pending = sk.serverprios_pending[set][entry]
  if want == number and pending and sk.serverprios_sent[set][entry] == number then
    sk.serverprios_edits[set][entry] = number
    if serverprios_waiting(set, entry) then return end
    -- it never answered, so it's sent again
    sk.serverprios_sent[set][entry] = nil
  end

  if want ~= number or sk.serverprios_sent[set][entry] == number then
    numbers[entry] = number
    servermade(set)[entry] = nil
    -- this takes the place of an earlier edit the game hasn't answered
    sk.serverprios_edits[set][entry] = nil
    svo.serverprios_save()
    -- an entry swapped with this one takes the new number
    sk.serverprios_applymoves()
    if want ~= number then
      svo.echof("%s is %d in the %s set, and the server keeps it at %d for now.", entry, number, set, want)
    else
      svo.echof("%s is %d in the %s set.", entry, number, set)
    end
    local action = toaction[(sk.serverentry(entry))]
    if action then sk.serverprios_checknocure(action, toserver) end
    return
  end

  sk.serverprios_edits[set][entry] = number
  serverprios_sendentry(set, entry, number)
end

local function serverprios_setof(word)
  if word == nil or word == "" then return 'normal' end
  if word == 'slowcuring' then return 'slowcuring' end
end

-- vset <aff> [slowcuring] <number> server
function sk.serverprios_vset(word, setword, number)
  -- defence or affliction in place of slowcuring says which a name is; the
  -- plural works too
  if setword == 'defence' or setword == 'defences' then
    sk.serverdefs_vset(word, number)
    return
  end
  local affonly = setword == 'affliction' or setword == 'afflictions'
  if affonly then setword = nil end

  -- a defence's name sets its number. A name that is an affliction too sets
  -- the affliction, and svof says how to set the defence: blindness,
  -- deafness and retribution are both, and an affliction is any name svof
  -- has for one or the game's list has
  local defnote
  if not affonly and (setword == nil or setword == "" or setword == 'slowcuring') then
    local def = serverdefword(word)
    if def then
      local toserver, toaction = sk.serverprionames()
      local base = tostring(word):match("^(%a[%a_]-)%d+$") or tostring(word)
      local listed = (svo.serverprios.normal or {})[base] or (svo.serverprios.slowcuring or {})[base]
      if not (toaction[base] or toserver[base] or listed) then
        sk.serverdefs_vset(def, number)
        return
      end
      defnote = ("%s is a defence too. To set the defence's number, use vset %s defence %s server."):format(word,
        word, tostring(number))
    end
  end
  local set = serverprios_setof(setword)
  if not set then
    svo.echof("To set a serverside priority, use vset <name> <number> server, or put slowcuring, defence, or "
      .."affliction before the number: vset <affliction> slowcuring <number> server sets the slowcuring set.")
    return
  end
  local why = serverprios_cantedit(set)
  if why then svo.echof("Can't set that serverside priority: %s.", why) return end

  number = tonumber(number)
  if not number or number < 1 or number > 26 then
    svo.echof("Can't set that serverside priority: the game's numbers go from 1 to 26, and 26 means ignore.")
    return
  end
  local entry
  entry, why = serverprios_resolve(word, set)
  if not entry then svo.echof("Can't set that serverside priority: %s.", why) return end

  serverprios_edit(set, entry, number)
  if defnote then svo.echof(defnote) end
end

-- vswap <aff> <aff> server, and vswapslow <aff> <aff> server for the
-- slowcuring set: the two entries swap the player's numbers
function sk.serverprios_vswap(word1, word2, set)
  local why = serverprios_cantedit(set)
  if why then svo.echof("Can't swap those serverside priorities: %s.", why) return end

  local a, b
  a, why = serverprios_resolve(word1, set)
  if not a then svo.echof("Can't swap those serverside priorities: %s.", why) return end
  b, why = serverprios_resolve(word2, set)
  if not b then svo.echof("Can't swap those serverside priorities: %s.", why) return end

  local na, nb = serverprios_own(set, a), serverprios_own(set, b)
  if not (na and nb) then
    svo.echof("Can't swap those serverside priorities: Svof has no number for %s.", na and b or a)
    return
  end
  if na == nb then
    svo.echof("%s and %s are both %d in the %s set, so there's nothing to swap.", a, b, na, set)
    return
  end
  serverprios_edit(set, a, nb)
  serverprios_edit(set, b, na)
end

-- vp serveraffs [slowcuring]: a curingset grouped by the number the game has,
-- like its own list, or by the one just sent, marked so. A mark says why the
-- game's number isn't the player's. In custom mode each of the player's
-- numbers has arrows, which move it and not a number svof keeps in its place.
-- around, an entry, cuts the list down to its surroundings. diffs, from
-- serverprios_compare, is where the list the game has just given differs, and
-- those are on the game's numbers, if it has them. diffs.sending is what
-- serverlist_unsent found
function sk.serverprios_show(set, around, diffs)
  set = set == 'slowcuring' and 'slowcuring' or 'normal'
  local toserver, toaction = sk.serverprionames()
  local custom = sk.customserverprios()
  local levels, near = {}, nil

  local function file(entry, number, mark, own)
    local function code(to)
      return ('svo.sk.serverprios_arrow("%s", "%s", %d)'):format(set, entry, to)
    end
    levels[number] = levels[number] or {}
    table.insert(levels[number], {name = entry, mark = mark, own = own, code = code})
    if entry == around then near = number end
  end

  if custom then
    local numbers = svo.serverprios[set]
    if not next(numbers or {}) then
      svo.echof("Svof doesn't have your serverside priorities yet. Use vconfig serverprios custom to read them.")
      return
    end
    local moved = serverprios_moved(set, toserver)
    local entries = {}
    for entry in pairs(numbers) do entries[entry] = true end
    for entry in pairs(servermade(set)) do entries[entry] = true end
    for name, stacks in pairs(svo.serverprios.stackignore or {}) do
      for stack in pairs(stacks) do entries[name .. "(" .. stack .. ")"] = true end
    end

    local differs = {}
    for _, diff in ipairs(diffs or {}) do
      differs[diff[1]] = diff
      entries[diff[1]] = true
    end
    local unsent = {}
    for _, entry in ipairs(diffs and diffs.sending or {}) do unsent[entry[1]] = true end

    for entry in pairs(entries) do
      local name, stack = sk.serverentry(entry)
      local action = toaction[name]
      local want = serverprios_want(set, entry, toaction, moved)
      -- a number just sent stands for the player's until the game answers
      local waiting = serverprios_waiting(set, entry)
      local own = waiting or numbers[entry]
      local mark
      if differs[entry] then
        want, mark = serverlist_differs(differs[entry], want)
      elseif action and serverkeeps26(action) then
        mark = not svo.serverignore[action] and "svof cures it" or svo.ignore[action] and "ignored" or "svof's rule"
      elseif stack and serverstackignored(entry) then
        mark = "stack ignored"
      elseif moved[entry] then
        mark = (sk.serverslick[set] and (name == toserver.asthma or own == 1)) and "autoslick" or "swapped"
      elseif waiting then
        mark, want = "sent", waiting
      elseif not own then
        mark = "follows " .. name
      end
      if unsent[entry] then mark = mark and mark ~= "sent" and mark .. ", sending" or "sending" end
      if mark and own and own ~= want and not differs[entry] then mark = mark .. ", yours " .. own end
      if want then file(entry, want, mark, own) end
    end
    svo.echof("Your serverside affliction priorities, %s set:", set)
  else
    local auto = sk.autoserverprios(set)
    for action, name in pairs(toserver) do
      if serverkeeps26(action) then
        file(name, 26, "svof cures it", nil)
      elseif auto[action] then
        file(name, auto[action], nil, nil)
      end
    end
    svo.echof("The serverside affliction priorities Svof works out from its own lists, %s set:", set)
  end

  if near then serverlist_wholelink(('svo.sk.serverprios_show("%s")'):format(set)) end
  serverlist_print(levels, near)

  if near then
    svo.showprompt()
    return
  end
  if custom then
    svo.echof("Affs at 26 are ignored. Affs on the same number are in alphabetical order, not the order the "
      .."server cures them in. To change one, click its arrows, or use vset <affliction> %s<number> server.",
      set == 'slowcuring' and "slowcuring " or "")
    if diffs then serverlist_showsending(diffs.sending) end
    serverlist_refreshlink(('svo.sk.serverprios_open("%s")'):format(set))
    if diffs and diffs[1] then serverprios_showdiffs({[set] = diffs}, set) end
  else
    svo.echof("To set these yourself, use vconfig serverprios custom.")
  end
  svo.showprompt()
end

-- vp serveraffs, and vshow's links: reads a curingset's list from the game
-- and shows it. Auto mode works its own out
function sk.serverprios_open(set)
  set = set == 'slowcuring' and 'slowcuring' or 'normal'
  if not sk.customserverprios() or not next(svo.serverprios[set] or {}) then sk.serverprios_show(set) return end
  serverlist_open(set, set, "curing priority list", function() sk.serverprios_show(set) end)
end

-- the list svof asked for to show it was read. What the game has isn't the
-- player's to take until they say so
function sk.serverprios_opened(set)
  local other = set == 'normal' and 'slowcuring' or 'normal'
  if not sk.serverread.opening[set] and sk.serverread.opening[other] then
    serverlist_opened(other)
    svo.echof("The game listed its %s set, not its %s set:", set, other)
  else
    serverlist_opened(set)
  end
  if not sk.customserverprios() or not next(svo.serverprios[set] or {}) then sk.serverprios_show(set) return end

  -- a send the game never answered, and the player's edit it was for
  local pending = sk.serverprios_pending[set]
  for entry in pairs(pending) do
    if not serverprios_onway(set, entry) then pending[entry], sk.serverprios_edits[set][entry] = nil, nil end
  end

  -- what the game has stands for what was sent, bar what is on its way
  local listed, sent = sk.serverread.sets[set], sk.serverprios_sent[set]
  for entry in pairs(sent) do
    if not pending[entry] and not serverunlisted[entry] then sent[entry] = nil end
  end
  for entry, number in pairs(listed) do
    if not pending[entry] then sent[entry] = number end
  end

  local diffs, told = {}, {}
  for _, diff in ipairs(serverprios_compare(set)) do
    -- a stack entry svof made for an affliction neither side has a number for
    -- is nil on both
    if not pending[diff[1]] and (diff[2] or diff[3]) then
      diffs[#diffs+1] = diff
      told[diff[1]] = true
    end
  end
  sk.serverread.told = sk.serverread.told or {}
  sk.serverread.told[set] = told
  -- leaving custom would save svof's, so the player has to choose first
  if diffs[1] then serverprios_compared(set, true) end
  diffs.sending = serverlist_unsent(pending, listed)
  sk.serverprios_show(set, nil, diffs)
end

-- an arrow of vp serveraffs: sets the entry's number as vset ... server does,
-- and shows the list again around it. The arrow can be from a list printed a
-- while ago
function sk.serverprios_arrow(set, entry, number)
  local why = serverprios_cantedit(set)
  if not why and not svo.serverprios[set][entry] and not serverprios_waiting(set, entry) then
    why = ("Svof has no number for %s in the %s set any more"):format(entry, set)
  end
  if why then svo.echof("Can't set that serverside priority: %s.", why) return end

  serverprios_edit(set, entry, number)
  sk.serverprios_show(set, entry)
end

-- over svof's own lists in custom mode: the server goes by them only for the
-- defences the player gave no number. set is the curingset the list is svof's
-- own of
function sk.serverprios_ownlistnote(set)
  if not sk.customserverprios() then return end
  svo.echofn("This is Svof's own list. The server goes by the order here only for defences you gave no number. "
    .."For the rest, see ")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("your serverside priorities", ('svo.sk.serverprios_open("%s")'):format(set),
    "View and change your serverside priorities", true)
  setUnderline(false)
  echo(".\n")
end

-- a value of a server export, as Lua that only builds tables
local function serverprios_serialise(value, depth)
  depth = depth or 0
  if type(value) ~= 'table' then return tostring(value) end
  local pad = ("  "):rep(depth)
  local keys = {}
  for key in pairs(value) do keys[#keys+1] = key end
  table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
  local out = {"{"}
  for _, key in ipairs(keys) do
    local k = type(key) == 'number' and ("[%d]"):format(key) or ("[%q]"):format(key)
    local v = type(value[key]) == 'string' and ("%q"):format(value[key]) or serverprios_serialise(value[key], depth + 1)
    out[#out+1] = ("%s  %s = %s,"):format(pad, k, v)
  end
  out[#out+1] = pad .. "}"
  return table.concat(out, "\n")
end

-- vexportprio <name> server: both curingsets, the swaps that are on, the
-- stacks ignored, and every defence mode's numbers
function sk.serverprios_exporttext(name)
  local s = {("-- Serverside priorities '%s' by %s, exported @ %s"):format(name, svo.sys.charname or "Unknown",
    os.date())}
  for _, key in ipairs({'normal', 'slowcuring', 'toggles', 'stackignore', 'defences'}) do
    s[#s+1] = key .. " = " .. serverprios_serialise(svo.serverprios[key] or {})
  end
  return table.concat(s, "\n") .. "\n"
end

-- where exports are kept
local function serverprios_folder()
  return getMudletHomeDir() .. "/svo/serverprios"
end

-- writes an export: its path, or nil and why not
local function serverprios_writeexport(name)
  local folder = serverprios_folder()
  svo.pl.dir.makepath(folder)
  local path = folder .. "/" .. name
  local file, err = io.open(path, "w")
  if not file then return nil, tostring(err) end
  local ok, writeerr = file:write(sk.serverprios_exporttext(name))
  -- a full disk can show up only once the file is closed
  local closed, closeerr = file:close()
  if not ok or not closed then
    os.remove(path)
    return nil, tostring(writeerr or closeerr)
  end
  return path
end

function sk.serverprios_export(name)
  local why = serverprios_cantedit('normal')
  if why then svo.echof("Can't export your serverside priorities: %s.", why) return end
  local path, err = serverprios_writeexport(name)
  if not path then svo.echof("Can't export your serverside priorities: %s.", err) return end
  svo.echof("Exported your serverside priorities to %s. To load them, use vimportprio %s server.", path, name)
end

-- the numbers in an export: all but its first line, which has its name and
-- date
local function serverprios_exportbody(text)
  return (text:gsub("^[^\n]*\n", ""))
end

-- the numbers in one of the exports, or nil when it's gone
local function serverprios_savedbody(name)
  local file = io.open(serverprios_folder() .. "/" .. name, "r")
  if not file then return nil end
  local text = file:read("*a")
  file:close()
  return text and serverprios_exportbody(text)
end

-- whether svof has both curingsets' numbers
local function serverprios_have()
  return next(svo.serverprios.normal or {}) and next(svo.serverprios.slowcuring or {}) and true or false
end

-- exports the player's numbers under a name of their own, and remembers it.
-- Returns nil and why when it couldn't
local function serverprios_newsave()
  local prios = svo.serverprios
  local base = os.date("before_auto_%Y_%m_%d_%H_%M_%S")
  local name, n = base, 1
  while serverprios_savedbody(name) do
    n = n + 1
    name = base .. "_" .. n
  end
  local path, err = serverprios_writeexport(name)
  if not path then return nil, err end

  prios.saves = prios.saves or {}
  table.insert(prios.saves, 1, name)
  prios.saves[4] = nil
  prios.offer = true
  if svo.serverprios_save() then
    svo.echof("Saved your serverside priorities to %s. Svof offers to restore them when you go back to custom.", path)
  else
    svo.echof("Saved your serverside priorities to %s. To restore them once you're back in custom, use "
      .."vimportprio %s server.", path, name)
  end
  return true
end

-- on leaving custom mode: saves the player's numbers, as the switch back to
-- custom reads the game's list, which has auto's by then.
-- svo.serverprios.saves has the names of the last three, newest first.
-- Numbers one of those has aren't saved again, so a trip that changes nothing
-- doesn't push the player's save out of reach. Returns nil and why when they
-- couldn't be saved, and true too when that's because the game's numbers can
-- differ from svof's: with anyway, svof's are saved all the same
local function serverprios_saveleaving(anyway)
  if not serverprios_have() then
    -- with serverside off there was nothing to read, and auto resets nothing
    if sk.serverpriosmodewas == 'custom' and conf.serverside then
      return nil, "Svof hasn't read them from the game"
    end
    return true
  end

  if conf.serverside and serverprios_unchecked() and not anyway then
    return nil, "the ones in the game can differ from Svof's, and only Svof's would be saved", true
  end

  local body = serverprios_exportbody(sk.serverprios_exporttext(""))
  for _, name in ipairs(svo.serverprios.saves or {}) do
    if serverprios_savedbody(name) == body then
      svo.serverprios.offer = true
      svo.serverprios_save()
      svo.echof("Your serverside priorities are already saved as %s. Svof offers to restore them when you go back "
        .."to custom.", name)
      return true
    end
  end
  return serverprios_newsave()
end

-- whether priority commands still wait to go out, in this tick's queues or
-- under the game's limit
local function serverprios_sending()
  for _, queue in ipairs({"affqueue", "affqueueslow", "defqueue", "defqueueslow", "priopending"}) do
    if next(sk[queue] or {}) then return true end
  end
  return false
end

-- once custom mode is back on, and the lists svof asked the game for are in
-- or given up on: links to restore what was saved on leaving it. After a
-- quick switch some of auto's commands still wait, and the game would confirm
-- them over restored numbers, so the links wait until they're out and the
-- game had two seconds to confirm the last
function sk.serverprios_offerrestore()
  local read = sk.serverread
  if not svo.serverprios.offer or read.asked or read.defasked or read.offertimer
    or not sk.customserverprios() then return end
  local sending = serverprios_sending()
  if sending or read.offerwaited then
    read.offerwaited = sending
    read.offertimer = tempTimer(2, function()
      read.offertimer = nil
      sk.serverprios_offerrestore()
    end)
    return
  end
  svo.serverprios.offer = nil
  svo.serverprios_save()

  -- the player can have deleted one
  local saves = {}
  for _, name in ipairs(svo.serverprios.saves or {}) do
    if serverprios_savedbody(name) then saves[#saves+1] = name end
  end
  if not saves[1] then
    svo.echof("The priorities Svof saved before auto mode aren't in %s anymore.", serverprios_folder())
    return
  end

  svo.echofn("To restore the priorities Svof saved before auto mode, click on a save (newest first): ")
  for i, name in ipairs(saves) do
    if i > 1 then echo(", ") end
    setFgColor(unpack(svo.getDefaultColorNums))
    setUnderline(true)
    echoLink(name, 'svo.sk.serverprios_import("'..name..'")', "Restore these priorities, and send the game what differs", true)
    setUnderline(false)
    resetFormat()
  end
  echo("\n")
end

-- vshow's link to auto: says what the switch does, and leaves the command in
-- the command line for the player to confirm
function sk.serverprios_warnauto()
  -- a link from before the last switch
  if conf.serverprios ~= 'custom' then svo.ashow() return end

  -- when svof stays in custom at the first try, as sk.serverpriosmode does
  local have = serverprios_have()
  local twice = conf.serverside and (not have or serverprios_unchecked())
  local saving = "Svof saves yours first, and offers to restore them when you go back to custom."
  if not have then
    saving = "Svof hasn't read yours from the game, so it can't save them first."
  elseif twice then
    saving = "The ones in the game can differ from Svof's, and Svof can only save its own."
  end
  svo.echof("Going back to auto resets your serverside priorities in the game%s, and Svof sends its own instead. %s "
    .."It also turns the game's %saffliction curing, sipping, batch, and reporting on, and sets its defence "
    .."upkeep and health or mana priority from Svof's. %s",
    conf.serverside and "" or " once serverside is on",
    saving,
    conf.paused and "" or "curing, ",
    twice and "To go ahead, use the command twice within a minute." or "Press enter to go ahead.")
  printCmdLine("vconfig serverprios auto")
end

-- what an export holds, or nil and why not
function sk.serverprios_importtext(text)
  local env = {}
  local chunk, err
  if setfenv and loadstring then
    chunk, err = loadstring(text)
    if chunk then setfenv(chunk, env) end
  else
    chunk, err = load(text, "serverprios", "t", env)
  end
  if not chunk then return nil, err end
  local ok, runerr = pcall(chunk)
  if not ok then return nil, runerr end

  local loaded = {}
  for _, set in ipairs(serversets) do
    if type(env[set]) ~= 'table' then return nil, "it has no " .. set .. " set" end
    loaded[set] = {}
    for entry, number in pairs(env[set]) do
      if type(entry) ~= 'string' or not sk.serverentry(entry) or type(number) ~= 'number'
        or number < 1 or number > 26 then
        return nil, ("its %s set has %s = %s, which isn't an entry and a number from 1 to 26"):format(set,
          tostring(entry), tostring(number))
      end
      loaded[set][entry] = number
    end
  end
  loaded.toggles = {}
  for _, toggle in ipairs(type(env.toggles) == 'table' and env.toggles or {}) do
    if sk.serverswaps[toggle] then loaded.toggles[#loaded.toggles+1] = toggle end
  end
  for name, stacks in pairs(type(env.stackignore) == 'table' and env.stackignore or {}) do
    if type(name) == 'string' and type(stacks) == 'table' then
      for stack, on in pairs(stacks) do
        if type(stack) == 'number' and stack >= 2 and on == true then
          loaded.stackignore = loaded.stackignore or {}
          loaded.stackignore[name] = loaded.stackignore[name] or {}
          loaded.stackignore[name][stack] = true
        end
      end
    end
  end
  loaded.defences = {}
  for mode, numbers in pairs(type(env.defences) == 'table' and env.defences or {}) do
    if type(mode) == 'string' and type(numbers) == 'table' then
      loaded.defences[mode] = {}
      for def, number in pairs(numbers) do
        if type(def) == 'string' and type(number) == 'number' and number >= 1 and number <= 25 then
          loaded.defences[mode][def] = number
        end
      end
    end
  end
  return loaded
end

-- takes what an export holds, and sends the game what differs from it
function sk.serverprios_takeexport(loaded)
  svo.serverprios.made = {}
  for _, set in ipairs(serversets) do svo.serverprios[set] = loaded[set] end
  svo.serverprios.toggles = loaded.toggles
  svo.serverprios.stackignore = loaded.stackignore
  for name, stacks in pairs(loaded.stackignore or {}) do
    for stack in pairs(stacks) do
      local entry = name .. "(" .. stack .. ")"
      for _, set in ipairs(serversets) do
        if not svo.serverprios[set][entry] then servermade(set)[entry] = true end
      end
    end
  end
  -- the defence numbers of the modes the player has
  local skipped = {}
  for mode, numbers in pairs(loaded.defences or {}) do
    if defkeepup[mode] then
      servermodenumbers(mode)
      svo.serverprios.defences[mode] = numbers
    else
      skipped[#skipped+1] = mode
    end
  end
  table.sort(skipped)
  signals.saveconfig:emit()

  -- what was sent stands for what the game has, so only what differs goes
  local toserver, toaction = sk.serverprionames()
  for _, set in ipairs(serversets) do serverprios_sendset(set, toserver, toaction) end
  serverprios_refreshoverridden(toserver, toaction)
  sk.serverdefs_sendall()
  serverprios_checked('normal', 'slowcuring', 'defences')
  return skipped
end

-- vimportprio <name> server
function sk.serverprios_import(name)
  local why = serverprios_cantedit('normal')
  if why then svo.echof("Can't import serverside priorities: %s.", why) return end
  local path
  if not name or name == "" then
    -- with no name, ask for the file, as vimportprio does for svof's own lists
    path = invokeFileDialog(true, "Select the serverside priorities you'd like to import")
    if not path or path == "" then svo.echof("Cancelled; don't have anything to import.") return end
    name = path
  else
    path = getMudletHomeDir() .. "/svo/serverprios/" .. tostring(name)
  end
  local file = io.open(path, "r")
  if not file then svo.echof("Can't import serverside priorities: there's no %s.", path) return end
  local text = file:read("*a")
  file:close()

  local loaded
  loaded, why = sk.serverprios_importtext(text)
  if not loaded then svo.echof("Can't import serverside priorities from %s: %s.", name, tostring(why)) return end
  local skipped = sk.serverprios_takeexport(loaded)
  svo.echof("Imported your serverside priorities from %s, and sent the game what differs.", name)
  if skipped[1] then
    svo.echof("You have no %s defence mode%s, so Svof left out %s defence numbers.", svo.concatand(skipped),
      skipped[2] and "s" or "", skipped[2] and "their" or "its")
  end
end

-- the list commands without server change only svof's own lists: in custom
-- mode, svof says once a session how to edit the server's
function sk.serverprios_remind()
  if not sk.customserverprios() or sk.serverwarned.reminded then return end
  sk.serverwarned.reminded = true
  svo.echof("That changed Svof's own list. Your serverside priorities are your own in custom mode: to edit them, "
    .."put server at the end, as in vset paralysis 3 server, or click them in vp serveraffs.")
end

-- vcleargaps <balance> server
function sk.serverprios_refusecleargaps()
  svo.echof("Svof doesn't clear gaps on the server: the server only goes by which number comes first, so an "
    .."empty number does no harm.")
end

--[[ warnings about the player's own numbers ]]

-- what svof last warned about, so each warning prints once for each change:
-- the curingsets in which nothing cures an action, and the names svof found
-- missing from the game's list
sk.serverwarned = {nocure = {}, missing = {}}

-- the curingsets in which every number the table has for an action is 26
local function serverprios_all26(action, name)
  local sets = {}
  for _, set in ipairs(serversets) do
    local numbers = svo.serverprios[set]
    if numbers and next(numbers) then
      local any, all26 = false, true
      for _, entry in ipairs(serverprios_entriesof(set, name)) do
        -- the player's own numbers: not a stack svof made or ignores
        if numbers[entry] then
          any = true
          if numbers[entry] ~= 26 then all26 = false end
        end
      end
      if any and all26 then sets[#sets+1] = set end
    end
  end
  return sets
end

-- an action the server is meant to cure, with nothing ignoring it, that is
-- at 26 all the same: the server doesn't cure it, and neither does svof
function sk.serverprios_checknocure(action, toserver)
  if not sk.customserverprios() then return end
  toserver = toserver or sk.serverprionames()
  local name = toserver[action]
  if not name then return end

  local sets = (svo.serverignore[action] and not serverkeeps26(action)) and serverprios_all26(action, name) or {}
  local now = sets[1] and table.concat(sets, " and ") or nil
  local was = sk.serverwarned.nocure[action]
  sk.serverwarned.nocure[action] = now
  if not now or now == was then return end

  svo.echofn("%s is at 26 in the %s set%s, so nothing cures it: Svof leaves it to serverside. ", action, now,
    sets[2] and "s" or "")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("Give it a number", 'svo.sk.serverprios_givenumber("'..action..'")',
    "Give "..action.." the number auto mode would, in each set where it's at 26", true)
  setUnderline(false)
  echo(" or ")
  setUnderline(true)
  echoLink("let Svof cure it", 'svo.unsetserverignore("'..action..'")', "Have Svof cure "..action.." itself", true)
  setUnderline(false)
  echo(".\n")
end

-- the link of that warning: the number auto mode would give the action, or
-- 25, in each curingset where all of it is at 26
function sk.serverprios_givenumber(action)
  if not sk.customserverprios() then return end
  local toserver = sk.serverprionames()
  local name = toserver[action]
  if not name then return end

  local given = {}
  for _, set in ipairs(serverprios_all26(action, name)) do
    local number = sk.autoserverprios(set)[action] or 25
    svo.serverprios[set][name] = number
    given[#given+1] = ("%d in the %s set"):format(number, set)
  end
  if not given[1] then return end

  signals.saveconfig:emit()
  sk.serverprios_refresh(action, toserver)
  sk.serverwarned.nocure[action] = nil
  svo.echof("Gave %s %s.", action, table.concat(given, " and "))
end

-- the player gave a number to something svof keeps at 26: svof put it back
-- to 26, and says why, and that the number is kept
function sk.serverprios_warnkept(action, entry, number)
  local _, stack = sk.serverentry(entry)
  local why, fix, code
  if not svo.serverignore[action] then
    why, fix, code = ("Svof cures %s itself"):format(action), "let serverside cure it",
      'svo.setserverignore("'..action..'")'
  elseif svo.ignore[action] then
    why, fix, code = ("%s is ignored"):format(action), "stop ignoring it", 'svo.toggle_ignore("'..action..'")'
  elseif stack and serverstackignored(entry) then
    why, fix, code = ("you ignore %s at %d stacks"):format(action, stack), "stop ignoring that stack",
      'svo.sk.serverprios_stackignore("'..action..'", '..stack..')'
  else
    why = ("Svof keeps %s off serverside while it's raised as a defence, or by its own rule"):format(action)
  end

  svo.echofn("%s, so the server keeps %s at 26. Your %d is saved for when the server cures it", why, entry, number)
  if fix then
    echo(": ")
    setFgColor(unpack(svo.getDefaultColorNums))
    setUnderline(true)
    echoLink(fix, code, fix, true)
    setUnderline(false)
  end
  echo(".\n")
end

-- the affliction actions svof leaves to the server whose names the game's
-- list of a curingset doesn't have: the server has no priority for them, so
-- it may not cure them at all, and svof doesn't either. GMCP reports some
-- afflictions the list doesn't have, so the name can be right. Each is said
-- once a session
function sk.serverprios_checkmissing(set)
  if not sk.customserverprios() then return end
  local listed = sk.serverread.sets[set]
  if not listed then return end

  local toserver = sk.serverprionames()
  local missing = {}
  for action, name in pairs(toserver) do
    if svo.serverignore[action] and not listed[name] and not serverunlisted[name]
      and not sk.serverwarned.missing[name] then
      sk.serverwarned.missing[name] = true
      missing[#missing+1] = action == name and name or (action .. " (" .. name .. ")")
    end
  end
  if not missing[1] then return end

  table.sort(missing)
  svo.echof("Svof leaves %s to serverside, but the game's priority list doesn't have %s, so the server might not "
    .."cure %s. To have Svof cure %s instead, use vshow serverside.", svo.concatand(missing),
    missing[2] and "them" or "it", missing[2] and "them" or "it", missing[2] and "them" or "it")
end

-- every warning that goes by the lists and the table, after they were read
function sk.serverprios_warnall()
  for _, set in ipairs(serversets) do sk.serverprios_checkmissing(set) end
  local toserver = sk.serverprionames()
  for action in pairs(toserver) do sk.serverprios_checknocure(action, toserver) end
end

-- drops the sync's memory of what it sent, so the next one sends everything
local function serverprios_forgetsync()
  for balance in pairs(sk.priochangecache) do
    if balance ~= 'special' then sk.priochangecache[balance] = nil end
  end
  sk.priosbeforechange = sk.getblankbeforestateprios()
end

-- after a refused switch to auto: asks for the game's lists again, unless
-- they're on their way, as a second set would be taken for ones the player
-- asked for. svof's commands go out first, so the lists have them
local function serverprios_askagain()
  local read = sk.serverread
  if read.refusedtimer or not read.refused or not sk.customserverprios()
    or read.asked or read.defasked or read.deflist then return end
  if serverprios_sending() then
    read.refusedtimer = tempTimer(0.5, function()
      read.refusedtimer = nil
      serverprios_askagain()
    end)
    return
  end
  sk.serverprios_ask('login')
end

-- vconfig serverprios: does the switch and says what it did. It stays in
-- custom the first time it can't save the player's numbers, or the game's can
-- differ from them
function sk.serverpriosmode()
  if conf.serverprios == 'custom' then
    -- autoslick starts again from the afflictions, in the new mode's numbers
    sk.serverslick = {}
    sk.serverpriosmodewas, sk.serverprios_savefailed, sk.serverread.refused = 'custom', nil, nil
    if not conf.serverside then
      svo.echof("Svof will keep your own serverside priorities once serverside is on (tn serverside).")
      return
    end

    svo.echof("Reading your serverside priorities from the game...")
    serverprios_forgetsent()
    sk.serverprios_ask('switch')
    -- in aeon, a switch queued by an aeon that started in auto this tick was
    -- worked out for auto: queue the right one behind it. Harmless when none
    -- is pending
    if sys.sync then sk.curingset_update() end
    sk.serversettings_ask()
    return
  end

  -- before anything below changes them. Auto chosen again in auto has nothing
  -- to save. When saving fails svof stays in custom, and a second try within
  -- a minute goes ahead even if it fails too. When the game's numbers can
  -- differ, svof stays and asks the game for them again, as the login's lists
  -- can be old by now, and shows what differs with the links to choose. A
  -- second try saves svof's, and stays if that fails. svo.config.set can mute
  -- svo.echof, and the player must see these, so they go out with echofn
  if sk.serverpriosmodewas ~= 'auto' then
    local failed = sk.serverprios_savefailed
    if failed and getEpoch() - failed.at > 60 then failed = nil end
    -- told is whether the player knows only svof's would be saved
    local told = failed and failed.told
    local saved, why, unchecked = serverprios_saveleaving(told)
    if not saved then
      if not failed or failed.unchecked or unchecked then
        sk.serverprios_savefailed = {at = getEpoch(), unchecked = unchecked, told = told or unchecked}
        conf.serverprios = 'custom'
        svo.echofn("Couldn't save your serverside priorities (%s), so Svof stays in custom%s. %s, use vconfig "
          .."serverprios auto again within a minute.", why,
          unchecked and " and reads the game's again, to show what differs" or "",
          unchecked and "To save Svof's and go to auto anyway" or "To go to auto even if they can't be saved")
        echo("\n")
        if unchecked then
          sk.serverread.refused = true
          serverprios_askagain()
        end
        return
      end
      svo.echofn("Couldn't save your serverside priorities (%s). Going to auto without a save.", why)
      echo("\n")
    end
  end
  sk.serverpriosmodewas, sk.serverprios_savefailed = 'auto', nil
  -- auto's numbers replace the game's, so what differed is gone
  sk.serverread.refused, sk.serverread.unchecked = nil, nil
  sk.serverslick = {}
  -- in aeon, a switch queued by an aeon that started in custom this tick was
  -- worked out for custom: queue auto's behind it
  if sys.sync then sk.curingset_update() end

  if not conf.serverside then
    svo.echof("Svof will work out your serverside priorities from its own lists once serverside is on.")
    return
  end

  local stacks = false
  for _, set in ipairs(serversets) do
    for entry in pairs(svo.serverprios[set] or {}) do
      if select(2, sk.serverentry(entry)) then stacks = true end
    end
  end

  -- only custom mode ignores single stacks: they get their numbers back. The
  -- set in use is reset next, so only the other one needs them sent
  local stackignores = sk.serverprios_stackignores()
  local other = sk.otherserverset()
  local numbers = svo.serverprios[other] or {}
  for _, ignored in ipairs(stackignores) do
    local name, entry = ignored[1], ignored[1] .. "(" .. ignored[2] .. ")"
    local number = numbers[entry] or numbers[name]
    if number and next(numbers) then serverprios_sendentry(other, entry, number) end
  end
  svo.serverprios.stackignore = nil

  -- what vconfig serverside on does for priorities
  serverprios_forgetsync()
  sk.sendpriocommand("curing PRIORITY RESET", sk.autoresetqueue())
  sk.priochangetimer = true
  sk.updateserversideprios()

  -- and the game's settings are svof's vconfig again, with the switches and
  -- Health/Mana Priority tn serverside on sends: the player may have changed
  -- any of them in custom mode
  sk.serverread.settingswarned = nil
  sk.serversettings_push()
  sk.serversettings_switchon()
  sk.priochangecache.special.healthormana = nil
  sk.serverspecials_send()

  svo.echof("Svof works out your serverside priorities from its own lists again, and sends the game its own settings.")
  if stackignores[1] then
    svo.echof("Only custom mode ignores single stacks, so the server cures every stack again.")
    signals.saveconfig:emit()
  end
  if stacks then
    svo.echof("The stack priorities you set are gone from the %s set, which was reset, and stay in the other. "
      .."Svof sends them again if you go back to custom.", sk.keptcuringset())
  end
end

-- keep at 26, or give the player's number back, as what svof cures and
-- ignores changes. These pass the action that changed
local function serverprios_changed(action)
  if type(action) ~= 'string' or not svo.dict[action] then return end
  sk.serverprios_refresh(action)
  sk.serverprios_checknocure(action)
end
signals["svo ignore changed"]:connect(serverprios_changed, "keep or give back a custom server priority")
signals["svo serverignore changed"]:connect(serverprios_changed, "keep or give back a custom server priority")

-- a few afflictions are kept at 26 by their own rule, which goes by keepup
-- and defup: blindness and deafness while they are kept as defences, burning
-- for a fire elemental
local function serverprios_ruleschanged()
  if not sk.customserverprios() then return end
  for action, entry in pairs(svo.dict) do
    if type(entry) == 'table' and entry.aff and entry.onservereignore then sk.serverprios_refresh(action) end
  end
end
for _, event in ipairs({"svo keepup changed", "svo switched defence mode", "svo done defup"}) do
  signals[event]:connect(serverprios_ruleschanged, "keep or give back custom server priorities by rule")
end

-- at login, check the game's numbers against the table: they can have been
-- changed from another client, or while svof was off
function sk.serverprios_login()
  -- the afflictions autoslick went by are gone with the old session
  sk.serverslick = {}
  -- the mode the settings came with, for sk.serverpriosmode
  sk.serverpriosmodewas = conf.serverprios == 'custom' and 'custom' or 'auto'
  -- a switch refused in the old session
  sk.serverprios_savefailed, sk.serverread.refused = nil, nil
  if not sk.customserverprios() then return end
  sk.serversettings_ask()
  if serverprios_have() then
    sk.serverprios_ask('login')
  else
    -- custom was chosen while serverside was off, so there are none yet
    sk.serverprios_ask('switch')
  end
end

-- logging in is when svo.logging_in, set on load and on connecting, goes
-- back to false
local serverprios_loggingin = false
signals.changecuring:connect(function()
  if svo.logging_in then
    serverprios_loggingin = true
  elseif serverprios_loggingin then
    serverprios_loggingin = false
    sk.serverprios_login()
  end
end, "check custom server priorities at login")

-- vconfig autoslick off gives asthma its number back
signals["svo config changed"]:connect(function(config)
  if config == 'autoslick' then sk.serverprios_autoslick() end
end, "autoslick in custom server priorities")

--[[ register all signals needed for this to work ]]

signals.sync:connect(function ()
  sk.curingset_update()
end, 'update curingset on aeon/retardation')

-- the game's switches svof needs on in auto mode, which it has no option for:
-- tn serverside on sends them, and so does the switch back to auto. Curing
-- itself goes on only while svof isn't paused
function sk.serversettings_switchon()
  svo.sendcuring("afflictions on")
  svo.sendcuring("sipping on")
  svo.sendcuring("batch on")
  svo.sendcuring("reporting on")
  if not conf.paused then svo.sendcuring('on') end
end

-- sends the game every curing setting svof has an option for: what vconfig
-- serverside on does in auto mode, and the switch back to auto
function sk.serversettings_push()
  -- initial sync of some config options.
  local option
  for _, optionname in ipairs({'healthaffsabove', 'mosshealth', 'mossmana'}) do
    if conf[optionname] == true then option = 'on'
    elseif conf[optionname] == false then option = 'off'
    else
      option = conf[optionname]
    end
    -- with vconfig moss off the game eats no moss, as the moss handlers below
    -- send it
    if optionname ~= 'healthaffsabove' and not conf.moss then option = 0 end

    svo.sendcuring(optionname.. " "..option)
  end

  if conf.keepup then
    svo.sendcuring("defences on")
  else
    svo.sendcuring("defences off")
  end

  -- focus and clot are sent whatever svof last sent, so the game has svof's
  -- now, and svof's own off is remembered or ended (serveroverride)
  if sk.canfocus() and conf.focus then
    svo.sendcuring("focus on")
    sk.priochangecache.special.focustoggle = true
    serveroverride('focus', false)
  else
    svo.sendcuring("focus off")
    sk.priochangecache.special.focustoggle = false
    serveroverride('focus', conf.focus and true or false)
  end
  sk.toggleinsomniaserver()
  sk.sendfocuswith()

  if sk.canclot() and conf.clot then
    svo.sendcuring("clot on")
    sk.clotting_on_serverside = true
    serveroverride('clot', false)
  else
    svo.sendcuring("clot off")
    sk.clotting_on_serverside = false
    serveroverride('clot', conf.clot and true or false)
  end
  svo.sendcuring("clotat "..conf.bleedamount)

  if not svo.serverignore.healhealth then
    svo.sendcuring("siphealth 0")
    sk.priochangecache.special.healhealth = 0
  else
    svo.sendcuring("siphealth "..conf.siphealth)
    sk.priochangecache.special.healhealth = conf.siphealth
  end

  if not svo.serverignore.healmana then
    svo.sendcuring("sipmana 0")
    sk.priochangecache.special.healmana = 0
  else
    svo.sendcuring("sipmana "..conf.sipmana)
    sk.priochangecache.special.healmana = conf.sipmana
  end

  if conf.curemethod == 'transonly' then
    svo.sendcuring("transmutation on")
    svo.sendcuring("fallback off")
  elseif conf.curemethod == 'conconly' then
    svo.sendcuring("transmutation off")
    svo.sendcuring("fallback off")
  elseif conf.curemethod == 'prefertrans' then
    svo.sendcuring("transmutation on")
    svo.sendcuring("fallback on")
  elseif conf.curemethod == 'preferconc' then
    svo.sendcuring("transmutation off")
    svo.sendcuring("fallback on")
  end

  svo.sendcuring("manathreshold "..conf.manause)
end

-- vconfig serverside
signals["svo config changed"]:connect(function(config)
  if config ~= 'serverside' then return end

  if conf.serverside then
    sk.priochangecache = {
      special = {
        focustoggle = conf.focus
      }
    }
    -- sync everything
    sk.priosbeforechange = sk.getblankbeforestateprios()
    if not sk.customserverprios() then
      sk.sendpriocommand("curing PRIORITY RESET", sk.autoresetqueue())
    elseif serverprios_have() then
      -- the player's own numbers, and 26 for what svof keeps there
      sk.serverprios_send()
      -- when the switch back to custom was made with serverside off
      sk.serverprios_offerrestore()
    else
      -- custom was chosen while serverside was off, so there are none yet
      sk.serverprios_ask('switch')
    end
    sk.priochangetimer = true
    sk.updateserversideprios()
    -- sync all special things like health
    sk.serverspecials_send()

    -- in custom mode the settings are the player's: read them, send none
    if sk.customserverprios() then
      sk.serversettings_ask()
    else
      sk.serversettings_push()
    end
  end
end, 'update serverside prios on config change')

signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'healthaffsabove') then return end

  local option
  if conf.healthaffsabove == true then option = 'on'
  elseif conf.healthaffsabove == false then option = 'off'
  else
    option = conf.healthaffsabove
  end

  svo.sendcuring("healthaffsabove "..option)
end, 'update healthaffsabove')

for _, optionname in ipairs({'mosshealth', 'mossmana'}) do
  signals["svo config changed"]:connect(function(config)
    if not (conf.serverside and config == optionname) then return end

    local option
    if conf.moss then
      option = conf[optionname]
    else
      option = '0'
    end

    svo.sendcuring(optionname .." "..option)
  end, 'update serverside ' .. optionname)
end

-- vconfig moss
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'moss') then return end

  if conf.moss then
    svo.sendcuring("mosshealth ".. (conf.mosshealth or 0))
    svo.sendcuring("mossmana ".. (conf.mossmana or 0))
  else
    svo.sendcuring("mosshealth 0")
    svo.sendcuring("mossmana 0")
  end

end, 'update serverside moss use amount')

-- sends clot on or off where svof wants it otherwise than it last sent: for
-- vconfig clot, and sk.toggleclotserver at every prompt
local function clotserver()
  if sk.canclot() and conf.clot and not sk.clotting_on_serverside then
    svo.sendcuring("clot on")
    sk.clotting_on_serverside = true
    serveroverride('clot', false)
  elseif not (sk.canclot() and conf.clot) and sk.clotting_on_serverside then
    svo.sendcuring("clot off")
    sk.clotting_on_serverside = false
    -- while corrupted, with vconfig clot on, the off is svof's own
    serveroverride('clot', conf.clot and true or false)
  end
end

signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'clot') then return end

  clotserver()
end, 'update serverside clot')

-- healhealth / siphealth
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'siphealth') then return end

  if not svo.serverignore.healhealth and sk.priochangecache.special.healhealth ~= 0 then
    svo.sendcuring("siphealth 0")
    sk.priochangecache.special.healhealth = 0
  elseif svo.serverignore.healhealth and sk.priochangecache.special.healhealth ~= conf.siphealth then
    svo.sendcuring("siphealth "..conf.siphealth)
    sk.priochangecache.special.healhealth = conf.siphealth
  end
end, 'update serverside siphealth')
signals["svo serverignore changed"]:connect(function(config)
  if not (conf.serverside and config == 'healhealth') then return end

  if not svo.serverignore.healhealth and sk.priochangecache.special.healhealth ~= 0 then
    svo.sendcuring("siphealth 0")
    sk.priochangecache.special.healhealth = 0
  elseif svo.serverignore.healhealth and sk.priochangecache.special.healhealth ~= conf.siphealth then
    svo.sendcuring("siphealth "..conf.siphealth)
    sk.priochangecache.special.healhealth = conf.siphealth
  end
end, 'update serverside healhealth')

-- healmana / sipmana
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'sipmana') then return end

  if not svo.serverignore.healmana and sk.priochangecache.special.healmana ~= 0 then
    svo.sendcuring("sipmana 0")
    sk.priochangecache.special.healmana = 0
  elseif svo.serverignore.healmana and sk.priochangecache.special.healmana ~= conf.sipmana then
    svo.sendcuring("sipmana "..conf.sipmana)
    sk.priochangecache.special.healmana = conf.sipmana
  end
end, 'update serverside sipmana')
signals["svo serverignore changed"]:connect(function(config)
  if not (conf.serverside and config == 'healmana') then return end

  if not svo.serverignore.healmana and sk.priochangecache.special.healmana ~= 0 then
    svo.sendcuring("sipmana 0")
    sk.priochangecache.special.healmana = 0
  elseif svo.serverignore.healmana and sk.priochangecache.special.healmana ~= conf.sipmana then
    svo.sendcuring("sipmana "..conf.sipmana)
    sk.priochangecache.special.healmana = conf.sipmana
  end
end, 'update serverside sipmana')

-- bleedamount
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'bleedamount') then return end

  svo.sendcuring("clotat "..conf.bleedamount)
end, 'update serverside clot amount')

-- manause
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'manause') then return end

  svo.sendcuring("manathreshold "..conf.manause)
end, 'update serverside manathreshold')

-- curemethod
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'curemethod' and not svo.logging_in) then return end

  if conf.curemethod == 'transonly' then
    svo.sendcuring("transmutation on")
    svo.sendcuring("fallback off")
  elseif conf.curemethod == 'conconly' then
    svo.sendcuring("transmutation off")
    svo.sendcuring("fallback off")
  elseif conf.curemethod == 'prefertrans' then
    svo.sendcuring("transmutation on")
    svo.sendcuring("fallback on")
  elseif conf.curemethod == 'preferconc' then
     svo.sendcuring("transmutation off")
     svo.sendcuring("fallback on")
  end
end, 'update serverside curemethod')

-- pause
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'paused' and not svo.logging_in) then return end

  -- send right away, so chained commands are done in proper order
  if conf.paused then
    sk.serversetting_sent("curing off")
    svo.force_send("curing off")
  else
    sk.serversetting_sent("curing on")
    svo.force_send("curing on")
  end
end, 'update serverside curing pause')

-- keepup
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'keepup' and not svo.logging_in) then return end

  -- in custom mode the game's Defence Upkeep is the player's switch, and
  -- vconfig keepup is only svof's own
  if sk.customserverprios() then sk.serversettings_warn() return end

  if conf.keepup then
    svo.sendcuring("defences on")
  else
    svo.sendcuring("defences off")
  end
end, 'update serverside keepup')

-- focuswithfulminated and focuswithguilt. The game has its own switch for
-- each, so hand it the decision rather than turning focus off and on as the
-- affliction comes and goes. sk.sendfocuswith sends one switch, or with no
-- argument all of them, as the initial sync above does.
local focuswith_affs = {'fulminated', 'guilt'}
function sk.sendfocuswith(only)
  for _, aff in ipairs(focuswith_affs) do
    if not only or aff == only then
      svo.sendcuring("focus "..(conf['focuswith'..aff] and "with" or "without")..aff)
    end
  end
end

for _, aff in ipairs(focuswith_affs) do
  signals["svo config changed"]:connect(function(config)
    if not (conf.serverside and config == 'focuswith'..aff and not svo.logging_in) then return end

    sk.sendfocuswith(aff)
  end, 'update serverside focus with '..aff)
end

signals["svo ignore changed"]:connect(sk.handleserversideswitch, "sk.handleserversideswitch")
signals["svo ignore changed"]:connect(sk.handleserversideswitch_keepup, "sk.handleserversideswitch_keepup")
signals["svo keepup changed"]:connect(sk.handleserversideswitch, "sk.handleserversideswitch")
signals["svo keepup changed"]:connect(sk.handleserversideswitch_keepup, "sk.handleserversideswitch_keepup")
signals["svo serverignore changed"]:connect(sk.handleserversideswitch, "sk.handleserversideswitch")
signals["svo serverignore changed"]:connect(sk.handleserversideswitch_keepup, "sk.handleserversideswitch_keepup")
signals["svo switched defence mode"]:connect(sk.handleserversideswitch, "sk.handleserversideswitch")
signals["svo done defup"]:connect(sk.handleserversideswitch, "sk.handleserversideswitch")

-- setup the block if serverside isn't on at load
signals["svo system loaded"]:connect(function()
  if not conf.serverside then
    signals["svo ignore changed"]:block(sk.handleserversideswitch)
    signals["svo ignore changed"]:block(sk.handleserversideswitch_keepup)
    signals["svo keepup changed"]:block(sk.handleserversideswitch)
    signals["svo keepup changed"]:block(sk.handleserversideswitch_keepup)
    signals["svo serverignore changed"]:block(sk.handleserversideswitch)
    signals["svo serverignore changed"]:block(sk.handleserversideswitch_keepup)
    signals["svo switched defence mode"]:block(sk.handleserversideswitch)
    signals["svo done defup"]:block(sk.handleserversideswitch)
  end
end, 'disable serverside functions when not using serverside')

-- toggle appropriately upon vconfig changed
signals["svo config changed"]:connect(function(config)
  if config ~= 'serverside' then return end

  if conf.serverside then
    signals["svo ignore changed"]:unblock(sk.handleserversideswitch)
    signals["svo ignore changed"]:unblock(sk.handleserversideswitch_keepup)
    signals["svo keepup changed"]:unblock(sk.handleserversideswitch)
    signals["svo keepup changed"]:unblock(sk.handleserversideswitch_keepup)
    signals["svo serverignore changed"]:unblock(sk.handleserversideswitch)
    signals["svo serverignore changed"]:unblock(sk.handleserversideswitch_keepup)
    signals["svo switched defence mode"]:unblock(sk.handleserversideswitch)
    signals["svo done defup"]:unblock(sk.handleserversideswitch)
  else
    signals["svo ignore changed"]:block(sk.handleserversideswitch)
    signals["svo ignore changed"]:block(sk.handleserversideswitch_keepup)
    signals["svo keepup changed"]:block(sk.handleserversideswitch)
    signals["svo keepup changed"]:block(sk.handleserversideswitch_keepup)
    signals["svo serverignore changed"]:block(sk.handleserversideswitch)
    signals["svo serverignore changed"]:block(sk.handleserversideswitch_keepup)
    signals["svo switched defence mode"]:block(sk.handleserversideswitch)
    signals["svo done defup"]:block(sk.handleserversideswitch)
  end
end, 'toggle serverside functions')


-- if we've got cadmus, and have one of the me.cadmusaffs afflictions, then we should focus
function sk.canfocus()
  -- check if we haven't got cadmus
  if not affs.cadmus then return true end

  -- if we do, and focus with cadmus is on, check if any of the affs we've got allow us to focus
  if conf.focuswithcadmus then
    -- iterate aff list, as that'll be smaller most of the time than cadmusaffs
    for aff in pairs(affs) do
      if me.cadmusaffs[aff] == true then return true end
    end
  end

  return false
end

-- a toggle in custom mode with no status: a vconfig change of its option is
-- kept for when the status arrives. With one kept, or with svof's own off to
-- send or to end, the status is asked for again
local function waitforstatus(option, config, ownoff)
  local read = sk.serverread
  if config == option then read.held[option] = true end
  if read.held[option] or ownoff then sk.serverstatus_want() end
end

function sk.togglefocusserver(config)
  if not (conf.serverside and sk.logged_in) then return end
  -- in custom mode, not before svof knows what the game has
  if sk.customserverprios() and not sk.serverread.status then
    waitforstatus('focus', config, conf.focus and (not sk.canfocus() or serveroverridden('focus')))
    return
  end

  if sk.canfocus() and conf.focus and not sk.priochangecache.special.focustoggle then
    svo.sendcuring("focus on")
    sk.priochangecache.special.focustoggle = true
    serveroverride('focus', false)
  elseif (not conf.focus or (conf.focus and not sk.canfocus())) and sk.priochangecache.special.focustoggle then
    svo.sendcuring("focus off")
    sk.priochangecache.special.focustoggle = false
    -- under cadmus, with vconfig focus on, the off is svof's own
    serveroverride('focus', conf.focus and true or false)
  end
end
signals.svogotaff:connect(sk.togglefocusserver, "sk.togglefocusserver")
-- use after prompt processing, not lost aff, so afflictions getting removed don't spam-toggle
signals.after_prompt_processing:connect(sk.togglefocusserver, "sk.togglefocusserver")
signals["svo config changed"]:connect(sk.togglefocusserver, "sk.togglefocusserver")

function sk.canclot()
  if (affs.corrupted and stats.currenthealth < sys.corruptedhealthmin) then
    return false
  else
    return true
  end
end

function sk.toggleclotserver()
  if not conf.serverside then return end
  -- in custom mode, not before svof knows what the game has
  if sk.customserverprios() and not sk.serverread.status then
    -- vconfig clot is sent as it is changed, so only svof's own off waits
    if conf.clot and (not sk.canclot() or serveroverridden('clot')) then sk.serverstatus_want() end
    return
  end

  clotserver()
end
-- use after prompt processing, not lost aff, so afflictions getting removed don't spam-toggle
signals.svogotaff:connect(sk.toggleclotserver, "sk.toggleclotserver")
signals.after_prompt_processing:connect(sk.toggleclotserver, "sk.toggleclotserver")


function sk.toggleinsomniaserver(config)
  if not (conf.serverside and sk.logged_in) then return end
  -- in custom mode, not before svof knows what the game has
  if sk.customserverprios() and not sk.serverread.status then
    waitforstatus('insomnia', config)
    return
  end

  if conf.insomnia and not sk.priochangecache.special.insomniatoggle then
    svo.sendcuring("insomnia on")
    sk.priochangecache.special.insomniatoggle = true
  elseif not conf.insomnia and sk.priochangecache.special.insomniatoggle then
    svo.sendcuring("insomnia off")
    sk.priochangecache.special.insomniatoggle = false
  end
end
signals["svo config changed"]:connect(sk.toggleinsomniaserver, "sk.toggleinsomniaserver")
-- a change that waits for a status asks for it again from the prompt too
signals.after_prompt_processing:connect(function()
  if sk.serverread.held.insomnia then sk.toggleinsomniaserver() end
end, "ask again for a status insomnia waits on")

--

-- lust and CURING REJECTION (Announce #5524). The game rejects every lust it
-- sees except from names on its whitelist, which is svof's whitelist mode
-- (vconfig autoreject white) with the lust list as the whitelist. It has no
-- blacklist, so in blacklist mode svof keeps rejecting itself. The game keeps
-- its switch across logins; whether its whitelist and assumed list survive one
-- isn't known, so svof reads the whitelist once a login and sends only what
-- differs from then on.

-- on: the switch as svof last set it, nil until then. confirmed: the switch
-- as the game's replies last said, nil until one does. awaiting_on: svof sent
-- ON and its reply hasn't come yet. whitelist: the game's whitelist by
-- lowercase name, nil until read. adds: names sent to it, in order, whose
-- replies haven't come yet. refused: names the game didn't know this login
sk.rejection = {adds = {}, refused = {}}

-- what svof knows of the game's rejection, dropped when a login or the
-- serverside switch may have changed it
local function forget_game_state()
  local state = sk.rejection
  state.on, state.confirmed, state.awaiting_on = nil, nil, nil
  state.whitelist, state.asked, state.adds, state.refused = nil, nil, {}, {}
end

-- svof's settings hand lust to the game's rejection
local function wants_serverrejects()
  return (conf.serverside and svo.serverignore.lovers and conf.autoreject == 'white'
    and not svo.ignore.lovers) and true or false
end

-- and the game has said its rejection is on. Until it does, svof rejects
-- itself: rejecting twice is harmless, rejecting nobody isn't
function svo.serverrejects()
  return (wants_serverrejects() and sk.rejection.confirmed) and true or false
end

-- takes the name a reply names off the adds still waiting for one, so a
-- reply to the player's own add takes none of svof's
local function add_answered(name)
  local adds = sk.rejection.adds
  for i, sent in ipairs(adds) do
    if sent:lower() == name:lower() then table.remove(adds, i) return end
  end
end

local function read_whitelist(names)
  local state = sk.rejection
  state.whitelist = {}
  for name in names:gmatch("[%a']+") do
    if name ~= "and" then state.whitelist[name:lower()] = name end
  end
  state.asked = nil
  sk.syncrejection()
end

-- the replies to svof's own commands, heard while it listens for them. The
-- switch's replies aren't here: they're always heard (below)
local rejection_replies = {
  {kind = 'begin', pattern = "You will not automatically reject the lust of: ", run = function()
    local names = line:match("lust of: (.*)%.$")
    if names then read_whitelist(names) return end
    -- not the whole list: the game may have wrapped it. It stays unread, and
    -- svof rejecting itself, rather than being taken for an empty one
    sk.rejection.unreadable = true
    svo.echof("Couldn't read your rejection whitelist from the game, so svof will keep rejecting lust itself.")
  end},
  {kind = 'exact', pattern = "You have no people that you will not automatically reject the lust of.", run = function()
    read_whitelist("")
  end},
  {kind = 'substring', pattern = " to your rejection whitelist.", run = function()
    local name = line:match("^You add (.+) to your rejection whitelist%.$")
      or line:match("^You have already added (.+) to your rejection whitelist%.$")
    if name then add_answered(name) end
  end},
  {kind = 'exact', pattern = "Add who to your rejection whitelist?", run = function()
    -- it doesn't say who, so it's the oldest add still waiting, as the game
    -- answers commands in the order they're sent
    local state = sk.rejection
    local name = table.remove(state.adds, 1)
    if not name then return end
    if state.whitelist then state.whitelist[name:lower()] = nil end
    -- don't send it again until the next login
    state.refused[name:lower()] = true
    svo.echof("The game doesn't know %s, on your lust list, so it can't whitelist them against rejection.", name)
  end},
  {kind = 'substring', pattern = " from your rejection whitelist.", run = function() end},
  {kind = 'substring', pattern = " is not currently on your rejection whitelist.", run = function() end},
}

local function rejection_listen()
  local state = sk.rejection
  if state.triggers then
    killTimer(state.listentimer)
  else
    state.triggers = {}
    local makers = {exact = tempExactMatchTrigger, begin = tempBeginOfLineTrigger, substring = tempTrigger}
    for _, reply in ipairs(rejection_replies) do
      state.triggers[#state.triggers+1] = makers[reply.kind](reply.pattern, function()
        if conf.gagserverside then deleteLine() end
        reply.run()
      end)
    end
  end
  -- the replies arrive within a few seconds; stop listening after that, so
  -- the player's own CURING REJECTION commands later aren't caught
  state.listentimer = tempTimer(10 + svo.getping(), function()
    for _, id in ipairs(state.triggers) do killTrigger(id) end
    if state.asked and not state.whitelist and not state.unreadable then
      svo.echof("The game didn't answer CURING REJECTION WHITELIST SHOW, so svof will keep rejecting lust itself.")
    end
    state.triggers, state.listentimer, state.asked, state.unreadable = nil, nil, nil, nil
    state.adds, state.awaiting_on = {}, nil
  end)
end

local function rejection_send(what)
  rejection_listen()
  svo.sendcuring("rejection " .. what)
end

-- The switch's replies. An OFF is heard whoever sent the command: after a
-- player's own CURING REJECTION OFF the game stops rejecting, so svof starts
-- again, and doesn't send ON against them (within a login: at the next one,
-- svof's settings send ON again). An ON hands lust over only as the
-- answer to svof's own ON (awaiting_on): unlike a [Curing]: line it can be
-- illusioned, and taking a false one would leave nobody rejecting. A
-- player's own ON leaves svof rejecting too, which is harmless. They're
-- gagged only while svof listens for the answers to its own commands.
-- svo.sk outlives a class change, so the last load's go first
local switch_replies = {
  {"You will now automatically reject the lust of your enemies.", true},
  {"You are already automatically rejecting the lust of your enemies.", true},
  {"You will no longer automatically reject the lust of your enemies.", false},
  {"You're already not rejecting the lust of your enemies.", false},
}
for _, id in ipairs(sk.rejection_switch_triggers or {}) do killTrigger(id) end
sk.rejection_switch_triggers = {}
for _, reply in ipairs(switch_replies) do
  local on = reply[2]
  sk.rejection_switch_triggers[#sk.rejection_switch_triggers+1] = tempExactMatchTrigger(reply[1], function()
    local state = sk.rejection
    if state.triggers and conf.gagserverside then deleteLine() end
    if on then
      if not state.awaiting_on then return end
      state.awaiting_on, state.confirmed = nil, true
      return
    end
    state.confirmed = false
    if wants_serverrejects() then
      svo.echof("The game's CURING REJECTION is off, so svof is rejecting lust itself now.")
    end
  end)
end

-- sends what it takes for the game's rejection to match svof's settings
function sk.syncrejection()
  if not conf.serverside then return end
  local state = sk.rejection

  if svo.logging_in then
    if not state.retry then
      state.retry = tempTimer(2, function() state.retry = nil sk.syncrejection() end)
    end
    return
  end

  if wants_serverrejects() then
    if not state.whitelist then
      if not state.asked then
        state.asked = true
        rejection_send("whitelist show")
      end
      return
    end

    -- the whitelist first, as the game asks, then the switch
    local add, remove, wanted = {}, {}, {}
    for name in pairs(me.lustlist) do
      local lower = name:lower()
      wanted[lower] = true
      if not state.whitelist[lower] and not state.refused[lower] then add[#add+1] = name end
    end
    for lower, name in pairs(state.whitelist) do
      if not wanted[lower] then remove[#remove+1] = name end
    end
    table.sort(add) table.sort(remove)
    for _, name in ipairs(add) do
      state.whitelist[name:lower()] = name
      state.adds[#state.adds+1] = name
      rejection_send("whitelist add " .. name)
    end
    for _, name in ipairs(remove) do
      state.whitelist[name:lower()] = nil
      rejection_send("whitelist remove " .. name)
    end

    if state.on ~= true then
      state.on, state.awaiting_on = true, true
      rejection_send("on")
    end
  elseif state.on ~= false then
    state.on, state.awaiting_on = false, nil
    rejection_send("off")
  end
end

signals["svo config changed"]:connect(function(config)
  if config == 'serverside' then
    -- the game's switch may have changed while serverside was off, and it
    -- would go on rejecting by a whitelist svof no longer keeps
    forget_game_state()
    if conf.serverside then
      sk.syncrejection()
    else
      rejection_send("off")
    end
  elseif config == 'autoreject' or config == 'lustlist' then
    sk.syncrejection()
  end
end, 'update serverside lust rejection')

local function syncrejection_for(action)
  if action == 'lovers' then sk.syncrejection() end
end
signals["svo serverignore changed"]:connect(syncrejection_for, 'update serverside lust rejection')
signals["svo ignore changed"]:connect(syncrejection_for, 'update serverside lust rejection')


function svo.setupserverside()
  if not conf.serverside then return end

  -- a new login: read the game's whitelist again, and set its switch
  forget_game_state()
  tempTimer(3 + svo.getping(), sk.syncrejection)

  svo.sendc("curingset new normal")
  svo.sendc("curingset new slowcuring")

  -- The full sync runs only when serverside is switched on, so a player who
  -- already had it on when focuswithfulminated and focuswithguilt arrived
  -- would never send the game either switch. Send both at every login.
  -- not in custom mode, where the game's switches are the player's
  if not sk.customserverprios() then sk.sendfocuswith() end

  if svo.serversidesetup then killTimer(svo.serversidesetup) end
  svo.serversidesetup = tempTimer(5+svo.getping(), function()
    svo.serversidesetup = nil
  end)
end
signals.charname:connect(svo.setupserverside, "svo.setupserverside")
signals.gmcpcharname:connect(svo.setupserverside, "svo.setupserverside")

function svo.hitcuringsetlimit()
  if not svo.serversidesetup then return end

  if not svo.conf.serverside then return end

  echo("\n")
  svo.echofn("You don't have enough curingset slots to enable serverside use - Svof requires two. View your curingsets with ")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("CURINGSET LIST", 'send"curingset list"', "CURINGSET LIST", true)
  setUnderline(false)
  echo(" and delete some with ")
  setUnderline(true)
  echoLink("CURINGSET DELETE", 'printCmdLine"curingset delete "', "CURINGSET DELETE", true)
  setUnderline(false)
  echo(".\n")

  svo.tntf_set('serverside', 'off', true)
end

-- what Svof handles instead of serverside by default; serverside handles the
-- rest. The first setup and (restore defaults) in vshow serverside both use it
sk.svof_handles_by_default = {
  impale        = true, -- serverside does not stack writhing atm
  daeggerimpale = true, -- writhed as impale is
  lovers        = true, -- lust: svof's until handed over in vshow server; serverside can reject only in whitelist mode (svo.serverrejects)
  selfishness   = true, -- doesn't take selfish off
}

-- Afflictions svof didn't have when a list was saved, which the game cures by
-- itself: each starts as the one named was, which has the same cure, so it goes to
-- whoever cured that one. svo.unsetserverignore keeps false for them, as
-- with none they'd start over
sk.added_to_serverside = {
  dazed            = 'deadening',
  dazzled          = 'crushedthroat',
  internalbleeding = 'serioustrauma',
}

function svo.setup_default_serverignore()
  if not next(svo.serverignore) then
    local list = sk.getallserversideactions()

    for _, action in ipairs(list) do
      svo.serverignore[action] = true
    end

    for action in pairs(sk.svof_handles_by_default) do
      svo.serverignore[action] = false
    end
  end

  for action, as in pairs(sk.added_to_serverside) do
    if svo.serverignore[action] == nil then svo.serverignore[action] = svo.serverignore[as] or false end
  end
end

function svo.hitaliaslimit()
  if not svo.serversidesetup then return end

  if not svo.conf.serverside then return end

  echo("\n")
  svo.echofn("You haven't got enough space for Svof's two serverside aliases - view list with ")
  setFgColor(unpack(svo.getDefaultColorNums))
  setUnderline(true)
  echoLink("ALIAS LIST", 'send"alias list"', "ALIAS LIST", true)
  setUnderline(false)
  echo(" and delete some with ")
  setUnderline(true)
  echoLink('CLEARALIAS', 'printCmdLine"clearalias "', 'CLEARALIAS', true)
  setUnderline(false)
  echo(".\n")

  svo.tntf_set('serverside', 'off', true)
end

end -- end of svo serverside loader

if svo.systemloaded then svo.loader.serverside() end