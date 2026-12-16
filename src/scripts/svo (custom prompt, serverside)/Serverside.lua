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
    -- old class and is resent from scratch after this
    sk.affqueue, sk.defqueue, sk.affqueueslow, sk.defqueueslow = {}, {}, {}, {}
    sk.priolength = {affqueue = 0, affqueueslow = 0, defqueue = 0, defqueueslow = 0}
    sk.clearpriocommands()
    send("curingset switch "..(sys.sync and "slowcuring" or "normal"), false)
    for _, queue in ipairs({"normal", "slow"}) do
      sk.sendpriocommand("curing priority reset", queue)
      sk.sendpriocommand("curing priority defence list reset", queue)
    end
  else
    svo.sendcuringprio("reset","affliction")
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
  -- health and mana order, which the diff doesn't cover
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

  -- caps at 25, so pool everything after on 25
  if priority > 25 then priority = 25 end

  -- if already in cache at same priority, don't send
  if cache[action] == priority then
    svo.debugf("%s is already on %s, ignoring", action, cache[action])
    return
  else
    cache[action] = priority
  end

  gamename = svo.dict[action].gamename and svo.dict[action].gamename or action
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

  -- if already in cache at same priority, don't send
  if cache[action] == 'ignore' then
    svo.debugf("%s is already on %s, ignoring", action, cache[action])
    return
  else
    cache[action] = 'ignore'
  end

  gamename = svo.dict[action].gamename and svo.dict[action].gamename or action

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
-- LIST and from the lines that answer a change. svof only keeps it for now:
-- nothing is sent, saved or decided from it.
--   sets       curingset name -> { [entry] = number }, with each entry named
--              as the list names it: 'paralysis', or 'unweavingmind(2)' for
--              exactly two stacks. Afflictions svof has no action for are
--              kept too. A set is here only once its whole list was read
--   active     the curingset in use, once the game has said which: in a
--              switch, or in a list's header
--   maxstacks  the game's affliction name -> the most stacks it said it has
--   list       the list being read, and reader, the trigger reading it
sk.serverread = sk.serverread or {sets = {}, maxstacks = {}}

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
  read.list = nil
  if read.reader then killTrigger(read.reader); read.reader = nil end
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
    if serverlist_closelevel(list) and next(list.entries) then
      read.sets[list.set] = list.entries
    end
    serverlist_stop()
    return
  end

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
    read.reader = tempRegexTrigger("^", "svo.sk.serverlist_line(line, isPrompt())")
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

  local entry, number = text:match("^You have set the '(.-)' affliction to the (%d+) priority%.$")
  if entry then
    number = tonumber(number)
    -- only into a set that was read whole: one entry alone would pass for
    -- knowing the set, and without the set in use there is nowhere to put it
    local entries = read.active and read.sets[read.active]
    if entries and sk.serverentry(entry) and number >= 1 and number <= 26 then
      entries[entry] = number
    end
    return
  end

  local aff, most = text:match("^The (%w+) affliction can only have up to (%d+) stacks%.$")
  if aff then
    read.maxstacks[aff] = tonumber(most)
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
  end
end

-- the name the game's priority list has for each affliction action, and the
-- action each of its names stands for. An action the game names another way
-- when it reports afflictions (sstosvoa) is found by that name too
function sk.serverprionames()
  local toserver, toaction = {}, {}

  for ssa, svoa in pairs(svo.dict.sstosvoa) do
    if type(svoa) == 'string' then toaction[ssa] = svoa end
  end

  for action, entry in pairs(svo.dict) do
    if type(entry) == 'table' and type(entry.aff) == 'table' and not entry.aff.notagameaff then
      local name = entry.gamename or action
      toserver[action] = name
      toaction[name] = action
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

--[[ register all signals needed for this to work ]]

signals.sync:connect(function ()
  if not conf.serverside then return end

  if sys.sync then
    svo.sendc("curingset switch slowcuring")
  else
    svo.sendc("curingset switch normal")
  end
end, 'update curingset on aeon/retardation')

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
    sk.sendpriocommand("curing PRIORITY RESET", "current")
    sk.priochangetimer = true
    sk.updateserversideprios()
    -- sync all special things like health
    for _, actiont in pairs(svo.dict) do
      for _, balancet in pairs(actiont) do
        if type(balancet) == 'table' and balancet.onprioswitch then
          balancet.onprioswitch()
        end
      end
    end

    -- initial sync of some config options.
    local option
    for _, optionname in ipairs({'healthaffsabove', 'mosshealth', 'mossmana'}) do
      if conf[optionname] == true then option = 'on'
      elseif conf[optionname] == false then option = 'off'
      else
        option = conf[optionname]
      end

      svo.sendcuring(optionname.. " "..option)
    end

    if conf.keepup then
      svo.sendcuring("defences on")
    else
      svo.sendcuring("defences off")
    end

    sk.togglefocusserver()
    sk.toggleclotserver()
    sk.toggleinsomniaserver()
    sk.sendfocuswith()

    if sk.canclot() and conf.clot then svo.sendcuring("clot on") else svo.sendcuring("clot off") end
    svo.sendcuring("clotat "..conf.bleedamount)

    if not svo.serverignore.healhealth then
      svo.sendcuring("siphealth 0")
      sk.priochangecache.special.healhealth = 0
    elseif svo.serverignore.healhealth then
      svo.sendcuring("siphealth "..conf.siphealth)
      sk.priochangecache.special.healhealth = conf.siphealth
    end

    if not svo.serverignore.healmana then
      svo.sendcuring("sipmana 0")
      sk.priochangecache.special.healmana = 0
    elseif svo.serverignore.healmana then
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

signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'clot') then return end

  if sk.canclot() and conf.clot and not sk.clotting_on_serverside then
    svo.sendcuring("clot on")
    sk.clotting_on_serverside = true
  elseif not (sk.canclot() and conf.clot) and sk.clotting_on_serverside then
    svo.sendcuring("clot off")
    sk.clotting_on_serverside = false
  end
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
    svo.force_send("curing off")
  else
    svo.force_send("curing on")
  end
end, 'update serverside curing pause')

-- keepup
signals["svo config changed"]:connect(function(config)
  if not (conf.serverside and config == 'keepup' and not svo.logging_in) then return end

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

function sk.togglefocusserver()
  if not (conf.serverside and sk.logged_in) then return end

  if sk.canfocus() and conf.focus and not sk.priochangecache.special.focustoggle then
    svo.sendcuring("focus on")
    sk.priochangecache.special.focustoggle = true
  elseif (not conf.focus or (conf.focus and not sk.canfocus())) and sk.priochangecache.special.focustoggle then
    svo.sendcuring("focus off")
    sk.priochangecache.special.focustoggle = false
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

  if sk.canclot() and conf.clot and not sk.clotting_on_serverside then
    svo.sendcuring("clot on")
    sk.clotting_on_serverside = true
  elseif not (sk.canclot() and conf.clot) and sk.clotting_on_serverside then
    svo.sendcuring("clot off")
    sk.clotting_on_serverside = false
  end
end
-- use after prompt processing, not lost aff, so afflictions getting removed don't spam-toggle
signals.svogotaff:connect(sk.toggleclotserver, "sk.toggleclotserver")
signals.after_prompt_processing:connect(sk.toggleclotserver, "sk.toggleclotserver")


function sk.toggleinsomniaserver()
  if not (conf.serverside and sk.logged_in) then return end

  if conf.insomnia and not sk.priochangecache.special.insomniatoggle then
    svo.sendcuring("insomnia on")
    sk.priochangecache.special.insomniatoggle = true
  elseif not conf.insomnia and sk.priochangecache.special.insomniatoggle then
    svo.sendcuring("insomnia off")
    sk.priochangecache.special.insomniatoggle = false
  end
end
signals["svo config changed"]:connect(sk.toggleinsomniaserver, "sk.toggleinsomniaserver")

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
  sk.sendfocuswith()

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