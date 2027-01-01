--[[
Logic-level test of vconfig serverprios custom: the player's own serverside
affliction priorities.

In auto mode svof works out the game's affliction priorities from its own
lists. In custom mode it takes them from the game's list into
svo.serverprios, keeps them up from the lines confirming a change, and sends
only two things: 26 for an affliction it cures itself or is told to ignore,
and the player's number when that ends. The defence numbers are the
player's too, for each defence mode, and keepup still decides which
defences are on the server's list.

This covers:
- the option's links in vshow, and the warning before auto
- leaving custom saving the player's numbers, and the links to restore them
- a switch to auto that svof refuses, because it can't save the numbers (a
  failed write, or numbers never read) or the login check isn't settled: the
  second try, the lists read again once svof's commands are out, and what
  settles the login check or opens it again
- the switch to custom, which reads both curingsets and changes no number
  the game already has right
- the sync sending no affliction numbers in custom mode, and still sending
  defence numbers
- a change made in game, by a confirmation line and by a list
- an ignore going on and coming off
- a reset in game
- the switch back to auto, and stack entries surviving the round trip
- a class change, and serverside going on, in custom mode
- svof's own sends, confirmed late or crossed by the player's edit, never
  taken as the player's numbers, and sends never confirmed stop waiting
- the check at login against a game that keeps what svof sends, and both
  answers to the differences it shows
- the game's lovers going to inlove and not to lust, which shares its name,
  and blindness sent as blind
- pva, avs and pvd as swaps of the server's numbers, in the order they went
  on, kept across a login, and never taken as the player's numbers
- autoslick putting asthma first in the server's numbers, and giving its
  number back
- vignore <aff> <count>: its refusals, one stack at 26 apart from the whole
  ignore, the stack entry svof makes following the plain one, the game's
  stack limit, and the switch to auto
- the warnings: nothing cures it, a number kept for something svof keeps at
  26, and an affliction left to the server that the game's list lacks, each
  once for each change
- the game's names from gamename or GMCP's, with none for svof's own
  afflictions, such as paradox
- vset, vswap and vswapslow with server at the end, which go into the table
  once the game confirms them, their refusals, vp serveraffs, the ss aff
  column of vp, export and import, and the reminder the plain forms give
- defences: the switch taking the game's numbers into the mode in use, the
  sync sending the player's numbers, edits in game and from vset, keepup
  deciding what is on the list, defence modes, vp serverdefs, the login
  check, and export and import; frost and the temperance morph sharing the
  game's name, a list read while svof's send waits, and each curingset's
  own places in the login check and a list read; a defence on two balances
  whose game keeps either place, vset temperance server for frost, the
  switch's read and the game's numbers kept after the login check leaving
  auto's places alone, and the switch sending the player's numbers to both
  curingsets; a number taken from a list the player asks for sent to the
  other curingset, and the switch and that list sending nothing to the
  curingset read, which has it; the game's numbers kept after the login
  check sent to both curingsets, after an edit in game too, and a number
  the switch takes for a defence off svof's list, which the switch takes
  off the game's list, or the game resets, sent to both once it goes on
  the list
- vconfig slowcuringset: the game staying on normal in aeon and retardation
  in custom mode, and auto mode ignoring it. Its switch at each edge of aeon,
  turning it on and off during aeon, a class change, the lists asked for, the
  switch to custom and to auto and back, the priority commands of each queue,
  a game left on slowcuring, an old config without it, and its line in vshow
- the clickable lists, vp serveraffs and vp serverdefs: the game's shape,
  the arrows on every number of the player's, a click sending one number and
  showing the list again around it, clicks ahead of the game's answer or
  never answered, vshow's links to them, and the note over svof's own lists
- opening one of them: it is read from the game first, what differs is
  shown with links to keep either side, what is on its way isn't told, and
  a list that is late, cut short or of the wrong curingset
- a curingset other than svof's two, the game's spam-limit refusal resending
  a batch, a defence list that never comes, and a class change keeping the
  sends that wait for the game
- quitting: qq and quit staying in the defence mode in custom mode and going
  to empty otherwise, and putting nothing away. The herbs in hand count as
  none once the connection ends and when svof starts, and the counts in the
  rift are the game's, asked for at login and after a class change. A class
  change keeps both, and applying sileris or quicksilver takes one off the
  count in hand

It runs the real loaders through tools/svof_world.lua and feeds the game's
lines to the handlers the trigger and the list's reader call. The lists are
the captures in tools/test_server_priority_list.lua, read from that file. It
proves what svof sends and keeps, not what the game does with it.

Run: lua tools/test_server_priority_custom.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function check(desc, ok, detail)
  checks = checks + 1
  if not ok then failures[#failures + 1] = desc .. (detail and (": " .. tostring(detail)) or "") end
end
local function eq(got, want, desc)
  check(desc, got == want, ("got %s, want %s"):format(tostring(got), tostring(want)))
end

-- ===== the captured lists =====

local LIST_PLAIN, LIST_DEFAULTS
do
  local f = assert(io.open("tools/test_server_priority_list.lua", "r"))
  local src = f:read("*a"):gsub("\r\n", "\n")
  f:close()
  LIST_PLAIN = assert(src:match("local LIST_PLAIN = %[%[\n(.-)%]%]"), "LIST_PLAIN not found")
  LIST_DEFAULTS = assert(src:match("local LIST_DEFAULTS = %[%[\n(.-)%]%]"), "LIST_DEFAULTS not found")
end
local LIST_SLOW = LIST_PLAIN:gsub("priority set normal", "priority set slowcuring", 1)
local LIST_SLOW_DEFAULTS = LIST_DEFAULTS:gsub("priority set normal", "priority set slowcuring", 1)

local SWITCH_NORMAL = "You will now cure using the normal set."
local SWITCH_SLOW = "You will now cure using the slowcuring set."
local RESET = "All your curing affliction priorities have been reset to defaults."

-- ===== one svof, with serverside on =====

-- class is Magi unless given
local function new_game(class)
  local w = world.new({ class = class or "Magi" })
  local svo = w.svo
  local g = { w = w, svo = svo, sk = svo.sk, mark = 0 }
  svo.conf.serverside = true

  -- the exports are kept in g.files, by path, once their folder is made.
  -- g.broken is what fails in writing one: "open", "write" or "close". With
  -- g.config, the config folder takes writes too. The world refuses the rest
  g.files, g.broken, g.config = {}, nil, false
  local realopen, realremove = w.env.io.open, w.env.os.remove
  svo.pl.dir.makepath = function(path) g.folder = path return true end
  w.env.io.open = function(path, mode)
    local export = tostring(path):find("/svo/serverprios/", 1, true)
    if not export and not (g.config and mode == "w") then return realopen(path, mode) end
    if mode == "w" then
      local broken = export and g.broken
      if export and path:match("^(.*)/") ~= g.folder then return nil, "no folder" end
      if broken == "open" then return nil, "no space" end
      g.files[path] = ""
      return {
        write = function(_, s)
          if broken == "write" then return nil, "no space" end
          g.files[path] = g.files[path] .. s
          return true
        end,
        close = function()
          if broken == "close" then return nil, "no space" end
          return true
        end,
      }
    end
    local text = g.files[path]
    return text and { read = function() return text end, close = function() return true end } or nil
  end
  w.env.os.remove = function(path)
    if not g.files[path] then return realremove(path) end
    g.files[path] = nil
    return true
  end

  function g.line(text, isprompt)
    w.env.line = text
    w.env.isPrompt = function() return isprompt or false end
    local readers = {}
    for _, t in ipairs(w.triggers) do
      if not t.killed and t.kind == "regex" and t.pattern == "^"
        and (t.code:find("serverlist_line", 1, true) or t.code:find("serverdeflist_line", 1, true)) then
        readers[#readers + 1] = t
      end
    end
    if not isprompt then svo.sk.serverprio_line(text) end
    for _, t in ipairs(readers) do
      if not t.killed then w.run(t.code, "reader") end
    end
  end
  function g.lines(text)
    for l in (text .. "\n"):gmatch("(.-)\n") do g.line(l) end
  end
  -- lets everything queued go out, past the pacing of CURING PRIORITY
  function g.settle()
    for _ = 1, 30 do w.advance(1) end
  end
  -- what was sent since the last call, as one string with a line per command
  -- now: only what has gone out already, with no time passing, for the
  -- moments svof waits on the game's answer
  function g.sent(now)
    if now then w.advance(0) else g.settle() end
    local out = {}
    for i = g.mark + 1, #w.sent do out[#out + 1] = w.sent[i] end
    g.mark = #w.sent
    return "\n" .. table.concat(out, "\n") .. "\n"
  end
  function g.echoed(text)
    for _, e in ipairs(w.echoes) do
      if e:find(text, 1, true) then return true end
    end
    return false
  end
  function g.count(set)
    local n = 0
    for _ in pairs(svo.serverprios[set] or {}) do n = n + 1 end
    return n
  end
  function g.mode(mode)
    svo.conf.serverprios = mode
    svo.sk.serverpriosmode()
  end
  -- the game's answer to svof asking for both lists
  function g.answer(slow, normal)
    g.line(SWITCH_SLOW)
    g.lines(slow)
    g.line(SWITCH_NORMAL)
    g.lines(normal)
  end
  return g
end

-- whether a sent priority command sets name to number: " name number" ends
-- at a space or the end of the line
local function sets(sent, name, number)
  return sent:find(" " .. name .. " " .. number .. "[ \n]") ~= nil
end
-- whether any affliction priority was sent: CURING PRIORITY, but not its
-- DEFENCE form and not a list
local function any_affliction(sent)
  for cmd in sent:gmatch("[^\n]+") do
    local lower = cmd:lower()
    if lower:find("^curing priority ") and not lower:find("^curing priority defence")
      and lower ~= "curing priority list" then
      return cmd
    end
  end
end

-- ===== the option =====

do
  local g = new_game()
  local option = g.svo.config_dict.serverprios
  check("the option exists", type(option) == "table")
  eq(option.check("auto"), true, "auto is a value")
  eq(option.check("custom"), true, "custom is a value")
  eq(option.check("other"), nil, "nothing else is")
  eq(g.sk.customserverprios(), false, "auto is the mode until custom is chosen")
  eq(type(g.svo.serverprios.normal), "table", "the table has the normal set")
  eq(type(g.svo.serverprios.slowcuring), "table", "and the slowcuring set")

  g.svo.conf.serverprios = "custom"
  eq(g.sk.customserverprios(), true, "custom with serverside on")
  g.svo.conf.serverside = false
  eq(g.sk.customserverprios(), false, "custom with serverside off does nothing")

  -- the game's lovers is the lover's curse, svof's inlove. svof's lovers
  -- action is lust, which has the same name and no priority in the game
  local toserver, toaction = g.sk.serverprionames()
  eq(toaction.lovers, "inlove", "the game's lovers is inlove, the lover's curse")
  eq(toserver.lovers, nil, "and lust, svof's lovers action, has no server priority")
end

-- ===== the option in vshow =====

do
  local g = new_game()
  local svo = g.svo
  -- the code of the link vshow shows for the mode, by its text
  local function modelink(serverprios, serverside)
    svo.conf.serverprios, svo.conf.serverside = serverprios, serverside
    local found = {}
    local env, old = g.w.env, g.w.env.echoLink
    env.echoLink = function(text, code)
      if text == "auto" or text == "custom" then found[#found + 1] = text .. ": " .. code end
    end
    svo.ashow()
    env.echoLink = old
    return table.concat(found, "\n")
  end

  local tocustom = "auto: if svo.conf.serverprios ~= 'custom' then svo.config.set('serverprios', 'custom', true) end "
    .."svo.ashow()"
  eq(modelink(nil, true), tocustom, "vshow shows auto until custom is chosen, with a link to custom")
  eq(modelink("auto", true), tocustom, "and when auto was chosen")
  eq(modelink("auto", false), tocustom, "and with serverside off")
  eq(modelink("custom", true), "custom: svo.sk.serverprios_warnauto()", "vshow shows custom, with a link to the warning")

  local typed
  g.w.env.printCmdLine = function(text) typed = text end
  g.sent()
  svo.sk.serverprios_warnauto()
  eq(typed, "vconfig serverprios auto", "the warning leaves the command in the command line")
  check("it says what auto resets", g.echoed("Going back to auto resets your serverside priorities in the game, and"))
  eq(svo.conf.serverprios, "custom", "and switches nothing")
  eq(g.sent(), "\n\n", "nor sends anything")
  svo.conf.serverside = false
  svo.sk.serverprios_warnauto()
  check("with serverside off, it says the reset waits for it", g.echoed("in the game once serverside is on"))

  svo.conf.serverprios, svo.conf.serverside = "auto", true
  g.w.run(tocustom:match("^auto: (.*)$"), "vshow link")
  eq(svo.conf.serverprios, "custom", "the auto link switches to custom")
  check("and starts the switch", g.echoed("Reading your serverside priorities from the game"))
  g.sent()
  g.w.run(tocustom:match("^auto: (.*)$"), "old vshow link")
  eq(g.sent(), "\n\n", "clicked again in custom, it doesn't read the game's list again")
end

-- ===== auto mode is as it was =====

do
  local g = new_game()
  g.sent()
  g.lines(LIST_PLAIN)
  eq(g.count("normal"), 0, "auto: a list read doesn't fill the table")
  g.svo.setignore("paralysis", true)
  -- a full sync, as serverside going on runs it
  g.sk.priosbeforechange = g.sk.getblankbeforestateprios()
  g.sk.priochangecache = { special = {} }
  g.sk.priochangetimer = true
  g.sk.updateserversideprios()
  local sent = g.sent()
  check("auto: the sync still sends 26 for an ignored affliction", sets(sent, "paralysis", 26), sent)
end

-- ===== the switch to custom =====

do
  local g = new_game()
  local svo, sk = g.svo, g.sk
  g.sent()

  g.mode("custom")
  local sent = g.sent(true)
  eq(sent, "\ncuringset switch slowcuring\ncuring priority list\ncuringset switch normal\ncuring priority list\n"
    .. "curing priority defence list\ncuring status\ncuring focus\n",
    "the switch asks for both lists, the set in use last, for the defence list, and then for the settings")

  -- svof handles impale itself by default, so the 26 the list has for it is
  -- svof's, and paralysis at 2 is the player's
  check("this test's premise: svof cures impale itself", not svo.serverignore.impale)
  check("and leaves paralysis to the server", svo.serverignore.paralysis == true)

  g.answer(LIST_SLOW, LIST_PLAIN)
  eq(g.count("normal"), 131, "the normal set's numbers are taken")
  eq(g.count("slowcuring"), 131, "and the slowcuring set's")
  eq(svo.serverprios.normal.paralysis, 2, "a number the game has is the player's")
  eq(svo.serverprios.normal.icebound, 1, "so is one for an affliction svof has no action for")
  eq(svo.serverprios.normal.impaled, sk.autoserverprios("normal").impale,
    "an affliction svof keeps at 26 gets auto's number, for when the server cures it again")
  check("which is not 26", svo.serverprios.normal.impaled ~= 26)
  check("the switch says what it took", g.echoed("Took your serverside priorities from the game: 131 in the normal"))
  eq(sk.serverread.asked, nil, "svof stops waiting for lists")

  -- the captured list has daeggerimpale at 2, and svof cures it itself
  sent = g.sent()
  check("an affliction svof cures that the list had a number for goes to 26", sets(sent, "daeggerimpale", 26), sent)
  check("in the slowcuring set too",
    sent:find("curingset switch slowcuring\ncuring priority[^\n]* daeggerimpale 26[^\n]*\ncuringset switch normal") ~= nil, sent)
  check("nothing the game already has right is sent", not sets(sent, "impaled", 26) and not sent:find(" paralysis "), sent)
  eq(svo.serverprios.normal.daeggerimpale, 2, "and the table keeps the list's number for it")

  -- ===== the sync sends no affliction numbers =====

  sk.priosbeforechange = sk.getblankbeforestateprios()
  sk.priochangecache = { special = {} }
  sk.priochangetimer = true
  sk.updateserversideprios()
  sent = g.sent()
  eq(any_affliction(sent), nil, "a full sync sends no affliction number in custom mode")
  check("and still sends defence numbers", sent:find("curing priority defence ", 1, true) ~= nil, sent)

  -- ===== a change made in game =====

  g.line("You have set the 'asthma' affliction to the 9 priority.")
  eq(svo.serverprios.normal.asthma, 9, "a confirmed change is the player's new number")
  g.line("You have set the 'unweavingmind(2)' affliction to the 6 priority.")
  eq(svo.serverprios.normal["unweavingmind(2)"], 6, "so is a stack entry")
  eq(svo.serverprios.slowcuring.asthma, 4, "the other set is left alone")
  eq(any_affliction(g.sent()), nil, "and svof sends nothing back")

  g.line("You have set the 'impaled' affliction to the 3 priority.")
  eq(svo.serverprios.normal.impaled, 3, "a number for an affliction svof cures is kept for later")
  sent = g.sent()
  check("and the game's goes back to 26", sets(sent, "impaled", 26), sent)
  g.line("You have set the 'impaled' affliction to the 26 priority.")
  eq(svo.serverprios.normal.impaled, 3, "svof's own 26 isn't taken as the player's number")
  eq(any_affliction(g.sent()), nil, "and isn't answered")

  -- ===== an ignore going on and coming off =====

  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  sent = g.sent()
  check("an ignored affliction goes to 26", sets(sent, "paralysis", 26), sent)
  check("in both sets", select(2, sent:gsub(" paralysis 26", "")) == 2, sent)
  g.line("You have set the 'paralysis' affliction to the 26 priority.")
  eq(svo.serverprios.normal.paralysis, 2, "and the table keeps the player's number")

  -- a list the player asks for while it is ignored
  g.lines((LIST_PLAIN:gsub("2:  paralysis, ", "2:  ", 1):gsub("26: blindness", "26: paralysis, blindness", 1)))
  eq(svo.serverprios.normal.paralysis, 2, "a list read meanwhile leaves the player's number")
  eq(svo.serverprios.normal.asthma, 4, "and takes the game's for the rest")
  g.sent()

  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  sent = g.sent()
  check("coming off ignore, it gets the player's number back", sets(sent, "paralysis", 2), sent)
  check("and nothing else is sent", select(2, sent:gsub("curing priority", "")) == 2, sent)

  -- ===== a reset in game =====

  g.line(RESET)
  sent = g.sent(true)
  check("a reset makes svof ask for the lists again", sent:find("curing priority list", 1, true) ~= nil, sent)
  g.answer(LIST_SLOW, LIST_DEFAULTS)
  eq(svo.serverprios.normal.latched, 1, "the table takes the game's defaults")
  eq(svo.serverprios.normal.paralysis, 1, "for every entry")
  eq(svo.serverprios.normal["unweavingmind(2)"], nil, "and loses the stack entry the reset cleared")
  eq(svo.serverprios.slowcuring.asthma, 4, "the set that wasn't reset keeps its numbers")
  sent = g.sent()
  check("svof puts back at 26 what it cures itself", sets(sent, "impaled", 26) and sets(sent, "daeggerimpale", 26), sent)
  check("and says so", g.echoed("Your serverside priorities were reset"))
  eq(svo.serverprios.normal.impaled, 2, "the table has the default for it, not 26")

  -- ===== a class change =====

  g.line("You have set the 'unweavingbody(2)' affliction to the 7 priority.")
  g.sent()
  sk.resetserversideprios()
  sent = g.sent()
  check("a class change doesn't reset the affliction priorities", not sent:find("curing priority reset", 1, true), sent)
  check("and still resets the defence list", sent:find("curing priority defence list reset", 1, true) ~= nil, sent)
  sk.resyncserversideprios()
  sent = g.sent()
  check("after it, the table goes out again", sets(sent, "paralysis", 1) and sets(sent, "unweavingbody2", 7), sent)
  check("with 26 for what svof cures", sets(sent, "impaled", 26) and not sets(sent, "impaled", 2), sent)

  -- ===== back to auto =====

  g.mode("auto")
  sent = g.sent()
  check("auto resets the set in use", sent:find("curing PRIORITY RESET", 1, true) ~= nil, sent)
  check("and sends its own numbers again", any_affliction((sent:gsub("curing PRIORITY RESET\n", ""))) ~= nil, sent)
  check("it says the stack priorities of the reset set are gone", g.echoed("The stack priorities you set are gone from the normal set"))
  eq(svo.serverprios.normal["unweavingbody(2)"], 7, "the table keeps them")

  -- ===== and to custom again =====

  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  eq(svo.serverprios.normal.paralysis, 2, "custom starts from what the game has now")
  eq(svo.serverprios.normal["unweavingbody(2)"], 7, "and keeps the stack entry the game lost")
  sent = g.sent()
  check("which it sends again", sets(sent, "unweavingbody2", 7), sent)

  -- ===== serverside going on in custom mode =====

  svo.signals["svo config changed"]:emit("serverside")
  sent = g.sent()
  check("serverside on doesn't reset the priorities", not sent:find("PRIORITY RESET", 1, true), sent)
  check("it sends the player's numbers", sets(sent, "paralysis", 2) and sets(sent, "icebound", 1), sent)
  check("and 26 for what svof cures", sets(sent, "impaled", 26), sent)
end

-- ===== custom chosen with serverside off =====

do
  local g = new_game()
  local svo = g.svo
  svo.conf.serverside = false
  g.mode("custom")
  eq(any_affliction(g.sent()), nil, "nothing is sent while serverside is off")
  check("svof says it starts with serverside", g.echoed("once serverside is on"))

  svo.conf.serverside = true
  svo.signals["svo config changed"]:emit("serverside")
  local sent = g.sent()
  check("serverside on asks for the lists, having no numbers yet", sent:find("curing priority list", 1, true) ~= nil, sent)
  check("and doesn't reset", not sent:find("PRIORITY RESET", 1, true), sent)
end

-- ===== a game that keeps what svof sends =====

-- the numbers the game has, starting from what svof read, with every
-- affliction number svof sent since put in, in order and in the curingset in
-- use. It stands in for the game at login
local function new_model(sets)
  local model = { sets = {}, active = "normal" }
  for set, entries in pairs(sets) do
    model.sets[set] = {}
    for entry, number in pairs(entries) do model.sets[set][entry] = number end
  end
  local listnames = { blind = "blindness", deaf = "deafness" }
  function model.apply(sent)
    for cmd in sent:gmatch("[^\n]+") do
      local set = cmd:match("^curingset switch (%w+)$")
      if set then model.active = set end
      local rest = cmd:match("^curing priority (.*)$")
      if rest and not rest:find("^defence") and rest ~= "list" and not rest:lower():find("^reset") then
        for name, number in rest:gmatch("(%S+) (%d+)") do
          local plain, stack = name:match("^(.-)(%d+)$")
          local entry = plain and (plain .. "(" .. stack .. ")") or (listnames[name] or name)
          model.sets[model.active][entry] = tonumber(number)
        end
      end
    end
  end
  function model.list(set)
    local levels = {}
    for entry, number in pairs(model.sets[set]) do
      levels[number] = levels[number] or {}
      table.insert(levels[number], entry)
    end
    local out = { "Your affliction curing priorities for the priority set " .. set .. ":" }
    for n = 1, 26 do
      table.sort(levels[n] or {})
      out[#out + 1] = (n .. ":  " .. table.concat(levels[n] or {}, ", ")):gsub("%s+$", "")
    end
    out[#out + 1] = "Affs with priority 26 are ignored."
    return table.concat(out, "\n")
  end
  return model
end

-- a custom-mode svof that has read the captured lists, and a game that keeps
-- what svof sends from then on
local function new_custom(class)
  local g = new_game(class)
  g.sent()
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.model = new_model(g.sk.serverread.sets)
  g.model.apply(g.sent())
  -- the game's answer to what svof sent, in the normal set
  function g.confirm(name, number)
    g.line(("You have set the '%s' affliction to the %d priority."):format(name, number))
  end
  function g.login()
    g.svo.logging_in = true
    g.svo.signals.changecuring:emit()
    g.svo.logging_in = false
    g.svo.signals.changecuring:emit()
  end
  function g.linked(code)
    for _, l in ipairs(g.w.links) do
      if l:find(code, 1, true) then return true end
    end
    return false
  end
  return g
end

-- ===== leaving custom saves the numbers, and custom offers them back =====

-- a custom-mode svof, in a session that began in custom, with 17 and 18 the
-- player's for paralysis, one stack ignored, and helpers for the saves
local function new_saving()
  local g = new_custom()
  local svo = g.svo
  svo.sk.serverprios_login()
  -- as when the login check found no difference
  svo.sk.serverread.asked = nil
  svo.sk.serverread.unchecked = nil
  g.sent()
  g.config = true
  -- Mudlet's, which svo.tablesave writes with: here, a line for each value
  g.w.env.table.pickle = function(t, file)
    for k, v in pairs(t) do
      if type(v) == "table" then g.w.env.table.pickle(v, file)
      else file:write(tostring(k) .. "=" .. tostring(v) .. "\n") end
    end
  end
  svo.serverprios.normal.paralysis = 17
  svo.serverprios.slowcuring.paralysis = 18
  svo.serverprios.stackignore = { unweavingbody = { [2] = true } }
  svo.serverprios.defences = { [svo.defs.mode] = { cloak = 4 } }

  -- every save falls in the same second, and the date an export has inside
  -- differs each time
  local dates = 0
  g.w.env.os.date = function(fmt)
    if fmt then return (fmt:gsub("%%%a", "00")) end
    dates = dates + 1
    return "date " .. dates
  end
  function g.saves()
    local n = 0
    for path in pairs(g.files) do if path:find("/svo/serverprios/", 1, true) then n = n + 1 end end
    return n
  end
  -- how often text was echoed since the last call
  local echoed = #g.w.echoes
  function g.said(text)
    local n = 0
    for i = echoed + 1, #g.w.echoes do if g.w.echoes[i]:find(text, 1, true) then n = n + 1 end end
    echoed = #g.w.echoes
    return n
  end
  -- what the restore links run, in order, from the links since the last call
  local mark = #g.w.links
  function g.offered()
    local out = {}
    for i = mark + 1, #g.w.links do
      out[#out + 1] = g.w.links[i]:match('svo%.sk%.serverprios_import%("[%w_]+"%)')
    end
    mark = #g.w.links
    return out
  end
  function g.defences()
    g.line("Your defence priorities for curing set normal:")
    g.line("cloak             : 3")
    g.line("", true)
  end
  -- the defences svof has, as the game's list, with other numbers or more
  -- defences if given
  function g.svofdefences(other)
    local list = {}
    for name, number in pairs((svo.sk.serverdefs_expected("normal"))) do list[name] = number end
    for name, number in pairs(other or {}) do list[name] = number end
    g.line("Your defence priorities for curing set normal:")
    for name, number in pairs(list) do g.line(name .. " : " .. number) end
    g.line("", true)
  end
  -- to custom, with the game on other numbers. nodefences: the defence list
  -- never comes
  function g.custom(nodefences)
    g.mode("custom")
    g.sent(true)
    g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
    eq(#g.offered(), 0, "nothing is offered before the defence list is in")
    if nodefences then g.w.advance(16) else g.defences() end
    -- the links wait for auto's last commands
    g.pass(10)
    return g.offered()
  end
  -- time in steps, for timers that start another
  function g.pass(seconds) for _ = 1, seconds do g.w.advance(1) end end
  function g.auto()
    g.mode("auto")
    return g.sent()
  end
  return g
end

-- the round trip
do
  local g = new_saving()
  local svo = g.svo
  local sent = g.auto()
  eq(g.saves(), 1, "auto saves the numbers")
  eq(g.said("Saved your serverside priorities to ./svo/serverprios/before_auto_"), 1, "and says where")
  check("and resets the game's", sent:find("PRIORITY RESET", 1, true) ~= nil, sent)
  local name = svo.serverprios.saves[1]
  check("the name is one vimportprio takes", name:find("^[%w_]+$") ~= nil, name)
  check("the names of the saves go to disk", (g.files["./svo/config/serverprios"] or ""):find(name, 1, true) ~= nil)
  g.auto()
  eq(g.saves(), 1, "auto again saves nothing")

  local links = g.custom()
  eq(#links, 1, "custom offers the save once the lists are in")
  check("this test's premise: custom took the game's number", svo.serverprios.normal.paralysis ~= 17)
  g.sent()
  g.w.run(links[1] or "", "restore link")
  eq(svo.serverprios.normal.paralysis, 17, "the link restores the player's number")
  eq(svo.serverprios.slowcuring.paralysis, 18, "in both sets")
  eq(svo.serverprios.defences[svo.defs.mode].cloak, 4, "the defence's")
  check("and the ignored stacks", (svo.serverprios.stackignore or {}).unweavingbody ~= nil)
  sent = g.sent()
  check("and sends it to the game", sets(sent, "paralysis", 17) and sets(sent, "paralysis", 18), sent)

  -- a reset in game offers nothing
  g.line(RESET)
  g.sent(true)
  g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
  g.w.advance(16)
  eq(#g.offered(), 0, "the offer is made once: a reset in game doesn't make it again")
end

-- trips that change nothing leave the save in reach
do
  local g = new_saving()
  local svo = g.svo
  g.auto()
  local first = svo.serverprios.saves[1]
  check("the offer is stored", g.files["./svo/config/serverprios"]:find("offer=true", 1, true) ~= nil)
  local links
  for trip = 1, 4 do
    links = g.custom()
    eq(#links, math.min(trip, 2), "the saves are offered on trip " .. trip)
    check("and the player's is there", table.concat(links, " "):find(first .. '"', 1, true) ~= nil, table.concat(links, " "))
    check("the offer made is stored too", not g.files["./svo/config/serverprios"]:find("offer=true", 1, true))
    g.said("")
    g.auto()
  end
  eq(g.saves(), 2, "auto's numbers are saved once")
  eq(g.said("Your serverside priorities are already saved as"), 1, "and svof says when it has them already")

  -- restoring and leaving again doesn't save the same numbers again either
  g.custom()
  svo.sk.serverprios_import(first)
  g.auto()
  eq(g.saves(), 2, "nor are restored numbers saved again")

  -- a change to any part of them is saved
  g.custom()
  svo.serverprios.slowcuring.paralysis = 7
  g.auto()
  eq(g.saves(), 3, "a change in the slowcuring set alone is saved")
  g.custom()
  svo.serverprios.defences[svo.defs.mode].cloak = 9
  g.auto()
  eq(g.saves(), 4, "and so is a defence's")
  eq(#svo.serverprios.saves, 3, "the last three are remembered")
  check("the newest first", g.files["./svo/serverprios/" .. svo.serverprios.saves[1]]:find('["cloak"] = 9', 1, true) ~= nil)

  g.files["./svo/serverprios/" .. svo.serverprios.saves[2]] = nil
  eq(#g.custom(true), 2, "a save the player deleted isn't offered, and no defence list is needed")
  g.auto()
  g.files = {}
  g.said("")
  eq(#g.custom(), 0, "with every save gone there are no links")
  eq(g.said("aren't in ./svo/serverprios anymore"), 1, "and svof says so")
  g.auto()
  eq(g.saves(), 1, "numbers whose save is gone are saved again")
end

-- a read that never finishes, or finishes another way, doesn't cost the
-- player what they change afterwards
for _, ending in ipairs({"timeout", "reset", "reset and timeout", "login", "auto"}) do
  local g = new_saving()
  local svo = g.svo
  g.auto()
  local first = svo.serverprios.saves[1]
  g.mode("custom")
  g.sent(true)
  g.line(SWITCH_SLOW)
  g.lines(LIST_SLOW_DEFAULTS)
  if ending == "timeout" then
    g.w.advance(16)
  elseif ending == "reset" then
    g.line(RESET)
    g.sent(true)
    g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
    g.w.advance(16)
  elseif ending == "reset and timeout" then
    g.w.advance(5)
    g.line(RESET)
    g.w.advance(11)
    eq(#g.offered(), 0, "nothing is offered while svof waits for the lists after a reset")
    g.w.advance(5)
  elseif ending == "login" then
    g.login()
    g.sent(true)
    g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
    g.w.advance(16)
    -- the login check found auto's numbers in the game
    svo.sk.serverprios_keepsvof()
    svo.sk.serverread.unchecked = nil
  else
    g.auto()
    g.w.advance(16)
    eq(#g.offered(), 0, "auto offers no restore")
    g.relinked = g.custom()
  end
  g.pass(10)
  check("after a " .. ending .. " in the read, the save is still offered",
    table.concat(g.relinked or g.offered(), " "):find(first .. '"', 1, true) ~= nil)
  svo.serverprios.normal.paralysis = 11
  g.auto()
  check("and what the player changes after it is saved",
    g.files["./svo/serverprios/" .. svo.serverprios.saves[1]]:find('["paralysis"] = 11', 1, true) ~= nil)
end

-- saves that fail
for _, broken in ipairs({"open", "write", "close"}) do
  local g = new_saving()
  local svo = g.svo
  g.broken = broken
  -- muted, as a script's call without echoback is
  g.said("")
  svo.config.set("serverprios", "auto")
  eq(g.said("(no space), so Svof stays in custom"), 1, "a failed " .. broken .. " is said, muted or not")
  eq(svo.conf.serverprios, "custom", "and custom stays")
  eq(svo.serverprios.saves, nil, "with no save")
  eq(g.saves(), 0, "nor part of one")
  check("no reset", not g.sent():find("PRIORITY RESET", 1, true))
  check("and the ignored stacks kept", svo.serverprios.stackignore ~= nil)

  g.w.advance(61)
  g.auto()
  eq(svo.conf.serverprios, "custom", "a try long after is a first try")
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  g.auto()
  eq(svo.conf.serverprios, "custom", "and so is one after choosing custom")
  g.said("")
  g.mode("auto")
  eq(svo.conf.serverprios, "auto", "a second try goes to auto")
  eq(g.said("Going to auto without a save"), 1, "and says it has no save")
  check("and resets the priorities", g.sent():find("PRIORITY RESET", 1, true) ~= nil)
end

do
  local g = new_saving()
  g.broken = "open"
  g.auto()
  g.broken = nil
  g.auto()
  eq(g.svo.conf.serverprios, "auto", "a second try that can save goes to auto")
  eq(g.saves(), 1, "and saves")

  g = new_saving()
  g.broken = "write"
  g.svo.sk.serverprios_export("mine")
  eq(g.said("Can't export your serverside priorities: no space."), 1, "vexportprio says when it fails")

  g = new_saving()
  g.config = false
  g.auto()
  eq(g.said("To restore them once you're back in custom, use vimportprio"), 1,
    "when the names of the saves can't be stored, svof says how to restore this one")
end

-- a refused switch keeps what autoslick moved
do
  local g = new_saving()
  local svo, sk = g.svo, g.sk
  sk.serverslick = { normal = true }
  g.broken = "open"
  g.auto()
  eq(sk.serverslick.normal, true, "a refused switch doesn't forget that autoslick moved asthma")
  g.broken = nil
  g.auto()
  eq(next(sk.serverslick), nil, "and one that goes ahead does")
  eq(svo.conf.serverprios, "auto", "this test's premise: it went ahead")
end

-- numbers svof never read
do
  local g = new_saving()
  local svo = g.svo
  svo.serverprios.normal, svo.serverprios.slowcuring = {}, { paralysis = 18 }
  svo.sk.serverprios_warnauto()
  eq(g.said("can't save them first"), 1, "the warning promises no save of numbers svof doesn't have")
  g.auto()
  eq(svo.conf.serverprios, "custom", "leaving custom without them is refused once")
  eq(g.said("Svof hasn't read them from the game"), 1, "and says why")
  eq(g.saves(), 0, "one curingset alone isn't saved")
  g.auto()
  eq(svo.conf.serverprios, "auto", "and goes ahead the second time")

  g = new_game()
  g.mode("auto")
  eq(g.svo.conf.serverprios, "auto", "auto on a new profile isn't refused")
  eq(next(g.files), nil, "and saves nothing")
end

-- which mode svof was in
do
  local g = new_saving()
  local svo, sk = g.svo, g.sk
  svo.sk.serverprios_warnauto()
  eq(g.said("Svof saves yours first"), 1, "the warning says the numbers are saved")
  svo.conf.serverprios = "auto"
  svo.sk.serverprios_warnauto()
  eq(g.said("Going back to auto resets"), 0, "an old link clicked in auto warns of nothing")
  svo.conf.serverprios = "custom"
  sk.serverpriosmodewas = nil
  g.auto()
  eq(g.saves(), 1, "before the login check svof can't tell the mode, and saves")

  svo.serverprios.normal.paralysis = 5
  sk.serverpriosmodewas = nil
  sk.serverprios_login()
  g.auto()
  eq(g.saves(), 1, "auto chosen in a session that began in auto saves nothing")
end

-- with serverside off
do
  local g = new_saving()
  local svo = g.svo
  svo.conf.serverside = false
  g.auto()
  eq(g.saves(), 1, "auto with serverside off saves too")
  g.mode("custom")
  eq(#g.offered(), 0, "custom with serverside off waits with the offer")
  svo.conf.serverside = true
  svo.signals["svo config changed"]:emit("serverside")
  g.pass(10)
  eq(#g.offered(), 1, "and makes it once serverside is on")
  svo.signals["svo config changed"]:emit("serverside")
  eq(#g.offered(), 0, "once")

  -- custom chosen and left with serverside off, before any list was read
  g = new_saving()
  g.svo.conf.serverside = false
  g.svo.serverprios.normal, g.svo.serverprios.slowcuring = {}, {}
  g.mode("auto")
  eq(g.svo.conf.serverprios, "auto", "with serverside off, leaving custom without numbers isn't refused")
end

-- the login check found other numbers in the game, or never got its lists: a
-- save would only have svof's, so the first try to leave is refused
for _, answer in ipairs({"none", "the game's", "svof's", "no lists", "defences"}) do
  local g = new_saving()
  local svo = g.svo
  local sk = svo.sk
  svo.serverprios.stackignore = nil
  svo.serverprios.defences = nil
  g.login()
  if answer ~= "no lists" then
    g.sent(true)
    g.answer(LIST_SLOW, LIST_PLAIN)
    g.defences()
  end
  g.w.advance(16)
  if answer == "defences" then sk.serverprios_keepsvof() end
  g.said("")
  local links = #g.w.links
  sk.serverprios_warnauto()
  eq(g.said("use the command twice within a minute"), 1, answer .. ": the warning says it takes two tries")
  if answer == "the game's" then
    sk.serverprios_keepgame()
    if g.linked("serverdefs_keepgame") then sk.serverdefs_keepgame("normal") end
    local kept = svo.serverprios.normal.paralysis
    check(answer .. ": this test's premise: the game's number was another", kept ~= 17, kept)
    g.auto()
    eq(svo.conf.serverprios, "auto", answer .. ": once chosen, one try is enough")
    check(answer .. ": and the save has the game's number", g.files["./svo/serverprios/" .. svo.serverprios.saves[1]]
      :find('["paralysis"] = ' .. kept .. ",", 1, true) ~= nil)
  elseif answer == "svof's" then
    sk.serverprios_keepsvof()
    if g.linked("serverdefs_keepsvof") then sk.serverdefs_keepsvof("normal") end
    g.auto()
    eq(svo.conf.serverprios, "auto", answer .. ": once chosen, one try is enough")
  else
    g.sent()
    g.mode("auto")
    eq(svo.conf.serverprios, "custom", answer .. ": the first try stays in custom")
    eq(g.saves(), 0, answer .. ": with nothing saved")
    eq(g.said("only Svof's would be saved"), 1, answer .. ": and says why")
    eq(#g.w.links, links, answer .. ": login's old lists aren't shown again")
    local asked = g.sent(true)
    check(answer .. ": and the game is asked again", asked:find("curing priority list", 1, true) ~= nil
      and asked:find("curing priority defence list", 1, true) ~= nil, asked)
    g.answer(LIST_SLOW, LIST_PLAIN)
    g.defences()
    local shown = table.concat(g.w.links, " ", links + 1)
    -- svof keeps three at 26 that the list has elsewhere, so the numbers differ here too
    check(answer .. ": the numbers' links come", shown:find("serverprios_keepgame", 1, true) ~= nil)
    check(answer .. ": the defences' links come", shown:find("serverdefs_keepgame", 1, true) ~= nil)
    g.broken = "open"
    g.auto()
    eq(svo.conf.serverprios, "custom", answer .. ": a second try that can't save them stays too")
    g.broken = nil
    g.auto()
    eq(svo.conf.serverprios, "auto", answer .. ": the next goes to auto")
    eq(g.saves(), 1, answer .. ": and saves svof's numbers")
  end
end

-- opens a curingset's list, with the game's answer
local function opened(g, set, list)
  g.svo.sk.serverprios_open(set)
  g.sent(true)
  if set == "slowcuring" then g.line(SWITCH_SLOW) end
  g.lines(list)
  if set == "slowcuring" then g.line(SWITCH_NORMAL) end
end

-- a choice made in one opened list settles that curingset only: the other one's
-- numbers still differ, so leaving custom could save old ones
for _, keep in ipairs({"serverprios_keepgame", "serverprios_keepsvof"}) do
  for set, other in pairs({normal = "slowcuring", slowcuring = "normal"}) do
    local g = new_saving()
    local sk = g.svo.sk
    g.svo.serverprios.defences = nil
    g.login()
    g.sent(true)
    g.answer(LIST_SLOW, LIST_PLAIN)
    g.w.advance(16)
    local unchecked = sk.serverread.unchecked or {}
    check(keep .. " " .. set .. ": this test's premise: both sets differ", unchecked.normal and unchecked.slowcuring)
    opened(g, set, set == "normal" and LIST_PLAIN or LIST_SLOW)
    sk[keep](set)
    unchecked = sk.serverread.unchecked or {}
    eq(unchecked[set], nil, keep .. " " .. set .. ": that set is settled")
    eq(unchecked[other], true, keep .. " " .. set .. ": the " .. other .. " one isn't")
  end
end

-- a list opened after the login check settled, that differs by then: leaving
-- custom waits for a choice, as it does after the login check
do
  local g = new_saving()
  local svo = g.svo
  local sk = svo.sk
  svo.serverprios.defences = nil
  opened(g, "normal", LIST_PLAIN)
  check("an opened list's warning comes", g.linked('serverprios_keepgame("normal")'))
  eq((sk.serverread.unchecked or {}).normal, true, "an opened list that differs is unchecked")
  g.mode("auto")
  eq(svo.conf.serverprios, "custom", "so the first try to leave stays in custom")
  eq(g.saves(), 0, "with nothing saved")

  -- the same for the defences
  g = new_saving()
  svo, sk = g.svo, g.svo.sk
  sk.serverdefs_open()
  g.sent(true)
  g.defences()
  check("an opened defence list's warning comes", g.linked("serverdefs_keepgame"))
  eq((sk.serverread.unchecked or {}).defences, true, "an opened defence list that differs is unchecked")

  -- an opened list's link, used after a login found more: what it didn't tell
  -- still differs
  g = new_saving()
  sk = g.svo.sk
  g.svo.serverprios.defences = nil
  opened(g, "normal", LIST_PLAIN)
  g.login()
  g.sent(true)
  g.answer(LIST_SLOW, (LIST_PLAIN:gsub(", stupidity", "", 1):gsub("stupidity, ", "", 1):gsub("\n20: *", "\n20: stupidity, ", 1)))
  sk.serverprios_keepgame("normal")
  check("this test's premise: the old link left stupidity", g.svo.serverprios.normal.stupidity ~= 20)
  eq((sk.serverread.unchecked or {}).normal, true, "an old link doesn't settle what it didn't tell")
end

-- what settles the login check without a choice: the same numbers, the lists
-- read again, or an import
for _, how in ipairs({"same", "read", "import"}) do
  local g = new_saving()
  local svo = g.svo
  local sk = svo.sk
  svo.serverprios.stackignore = nil
  svo.serverprios.defences = nil
  local function login()
    g.login()
    g.sent(true)
    g.answer(LIST_SLOW, LIST_PLAIN)
    g.defences()
    g.w.advance(16)
  end
  if how == "import" then sk.serverprios_export("mine") end
  login()
  if how == "same" then
    sk.serverprios_keepgame()
    sk.serverdefs_keepsvof("normal")
    g.pass(10)
    g.login()
    g.sent(true)
    -- the game's list, with the ones svof keeps at 26 there
    local list = LIST_PLAIN
    for _, name in ipairs({"daeggerimpale", "mindravaged", "scalded"}) do
      local rest, n = list:gsub(", " .. name, "", 1)
      if n == 0 then rest = list:gsub(name .. ", ", "", 1) end
      list = rest:gsub("26: ", "26: " .. name .. ", ", 1)
    end
    g.answer((list:gsub("priority set normal", "priority set slowcuring", 1)), list)
    g.svofdefences()
    g.w.advance(16)
  elseif how == "read" then
    g.line(SWITCH_SLOW)
    g.lines(LIST_SLOW)
    g.line(SWITCH_NORMAL)
    g.lines(LIST_PLAIN)
    -- a list with a defence svof doesn't keep up settles nothing
    g.defences()
    eq((sk.serverread.unchecked or {}).defences, true, "a list that still differs doesn't settle the defences")
    g.svofdefences()
  else
    sk.serverprios_import("mine")
  end
  g.auto()
  eq(svo.conf.serverprios, "auto", how .. ": settles the login check, so one try is enough")
end

-- no link while the defence list is still on its way
do
  local g = new_saving()
  g.auto()
  g.pass(20)
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
  g.pass(8)
  eq(#g.offered(), 0, "nothing is offered while svof waits for the defence list")
  g.defences()
  g.pass(8)
  eq(#g.offered(), 1, "and the link comes after it")
end

-- a refused try reads the game again: what the player changed since login
-- isn't shown as the game's old number, and no link brings that back
for _, now in ipairs({"changed", "same"}) do
  local g = new_saving()
  local svo = g.svo
  local sk = svo.sk
  svo.serverprios.stackignore = nil
  g.login()
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  g.w.advance(16)
  sk.serverprios_keepsvof()
  g.pass(10)
  local mode = svo.defs.mode
  svo.serverprios.defences[mode] = { cloak = 7 }
  g.said("")
  -- from a script, which mutes svo.echof while it runs
  svo.config.set("serverprios", "auto")
  eq(svo.conf.serverprios, "custom", now .. ": the difference from login still refuses the first try")
  g.sent(true)
  -- the numbers svof has, as the game's lists
  local model = new_model(sk.serverprios_sent)
  g.answer(model.list("slowcuring"), model.list("normal"))
  g.svofdefences(now == "changed" and { cloak = 7 })
  if now == "changed" then
    check("the game's number shown is the one it has now", g.echoed("cloak is on the game's list at 7")
      or g.echoed("cloak is 7 in the game"))
    sk.serverdefs_keepgame("normal")
    eq(svo.serverprios.defences[mode].cloak, 7, "and keeping the game's doesn't bring the old one back")
  end
  eq(g.said("Svof can save your serverside priorities now"), 1, now .. ": svof says when nothing differs")
  g.auto()
  eq(svo.conf.serverprios, "auto", now .. ": and then one try is enough")
  eq(g.saves(), 1, now .. ": with a save")
end

-- refused while the login's lists are on their way: they aren't asked for
-- twice, as the second would be taken for the player's
do
  local g = new_saving()
  g.login()
  g.sent(true)
  g.mode("auto")
  eq(g.svo.conf.serverprios, "custom", "refused while the login's lists are on their way")
  check("which aren't asked for again", not g.sent(true):find("curing priority list", 1, true))
end

-- the refusal, the word that the numbers are settled, and the second set of
-- lists
do
  local SETTLED = "Svof can save your serverside priorities now"
  -- a login whose lists differ. nodefences: the defence list is still to come
  local function differs(nodefences)
    local g = new_saving()
    g.login()
    g.sent(true)
    g.answer(LIST_SLOW, LIST_PLAIN)
    if not nodefences then g.defences() end
    g.said("")
    return g, g.svo, g.svo.sk
  end

  local g, svo, sk = differs()
  g.w.advance(16)
  sk.serverprios_warnauto()
  eq(g.said("Svof can only save its own"), 1, "the warning doesn't promise to save the game's numbers")
  -- from a script, which mutes svo.echof while it runs
  svo.config.set("serverprios", "auto")
  eq(g.said("so Svof stays in custom and reads the game's again"), 1, "a script's refused switch is said too")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  g.said("")
  sk.serverprios_keepsvof()
  eq(g.said(SETTLED), 0, "with the defences still to choose, svof doesn't say it can save them")
  sk.serverdefs_keepsvof("normal")
  eq(g.said(SETTLED), 1, "it does once they're chosen too")
  g.lines(LIST_PLAIN)
  eq(g.said(SETTLED), 0, "and not again at the player's next list")

  -- refused while the login's defence list is on its way
  g, svo, sk = differs(true)
  g.mode("auto")
  check("a defence list on its way isn't asked for twice",
    not g.sent(true):find("curing priority defence list", 1, true))
  g.defences()
  g.said("")
  sk.serverprios_keepsvof()
  sk.serverdefs_keepsvof("normal")
  eq(g.said(SETTLED), 1, "svof says the numbers are settled after that refusal too")

  -- refused soon after login: the login's wait doesn't end the new one, which
  -- would make a slow defence list the player's
  g, svo, sk = differs()
  g.w.advance(10)
  g.mode("auto")
  g.sent(true)
  g.w.advance(6)
  g.answer(LIST_SLOW, LIST_PLAIN)
  -- the player's 4 for cloak, which svof keeps up, against the game's 23
  svo.defkeepup[svo.defs.mode].cloak, svo.serverignore.cloak = true, true
  sk.serverdefs_pending.normal = {}
  g.line("Your defence priorities for curing set normal:")
  g.line("cloak : 23")
  g.line("", true)
  eq(svo.serverprios.defences[svo.defs.mode].cloak, 4, "a slow second defence list isn't taken as the player's")

  -- custom chosen again after the refusal
  g, svo, sk = differs()
  g.w.advance(16)
  g.mode("auto")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  g.mode("custom")
  g.sent(true)
  g.said("")
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  eq(g.said(SETTLED), 0, "custom chosen after a refusal doesn't tell the player to go to auto")
end

-- login's old link clicked while the lists are on their way, and the game has
-- other numbers by then
do
  local g = new_saving()
  local sk = g.svo.sk
  g.login()
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  g.w.advance(16)
  g.mode("auto")
  g.sent(true)
  sk.serverprios_keepgame()
  sk.serverdefs_keepgame("normal")
  g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
  g.defences()
  g.w.advance(61)
  g.mode("auto")
  eq(g.svo.conf.serverprios, "custom", "a difference found after an old link's answer still needs one")
  eq(g.saves(), 0, "and nothing is saved yet")
end

-- the defence list doesn't come after a refusal
do
  local g = new_saving()
  g.login()
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.said("")
  g.w.advance(16)
  eq(g.said("didn't list your serverside defences"), 0, "at login, a missing defence list isn't said")
  g.mode("auto")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.w.advance(16)
  eq(g.said("didn't list your serverside defences"), 1, "after a refusal, it is")
end

-- svof's commands go out before it asks again, or the lists wouldn't have them
do
  local g = new_saving()
  local sk = g.svo.sk
  g.login()
  g.w.advance(16)
  g.sent()
  sk.priopending = { { what = "curing priority asthma 3", queue = "normal" } }
  g.mode("auto")
  sk.priopendingtimer = nil
  check("svof doesn't ask while a command waits", not g.sent(true):find("curing priority list", 1, true))
  sk.priopending = {}
  g.w.advance(1)
  check("and asks once it's out", g.sent(true):find("curing priority list", 1, true) ~= nil)
end

-- a new login starts over
do
  local g = new_saving()
  g.login()
  g.w.advance(16)
  g.mode("auto")
  g.login()
  g.sent(true)
  g.mode("auto")
  eq(g.svo.conf.serverprios, "custom", "a refusal before a reconnect isn't the first try after it")
end

-- each part of the login check settles or reopens on its own
do
  local SETTLED = "Svof can save your serverside priorities now"
  -- a login whose lists differ, long enough ago that nothing is on its way
  local function differs()
    local g = new_saving()
    g.svo.serverprios.stackignore = nil
    g.login()
    g.sent(true)
    g.answer(LIST_SLOW, LIST_PLAIN)
    g.defences()
    g.w.advance(16)
    g.said("")
    return g, g.svo, g.svo.sk
  end

  -- custom chosen again takes the game's numbers, so nothing is left to choose
  local g, svo, sk = differs()
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  g.pass(10)
  g.auto()
  eq(svo.conf.serverprios, "auto", "custom chosen again settles the login check, so one try is enough")

  -- old links clicked while the lists are on their way: a difference in either
  -- kind of list counts again
  for _, kind in ipairs({"defences", "afflictions"}) do
    g, svo, sk = differs()
    g.mode("auto")
    g.sent(true)
    sk.serverprios_keepsvof()
    sk.serverdefs_keepsvof("normal")
    if kind == "defences" then
      local model = new_model(sk.serverprios_sent)
      g.answer(model.list("slowcuring"), model.list("normal"))
      g.defences()
    else
      g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
      g.svofdefences()
    end
    g.w.advance(61)
    g.mode("auto")
    eq(svo.conf.serverprios, "custom", kind .. " that differ after an old link's answer still need one")
    eq(g.saves(), 0, kind .. ": and nothing is saved yet")
  end

  -- the player's own list: its numbers are taken, so they don't differ anymore
  g, svo, sk = differs()
  sk.serverprios_keepsvof()
  svo.defkeepup[svo.defs.mode].cloak, svo.serverignore.cloak = true, true
  sk.serverdefs_pending.normal = {}
  g.svofdefences({ cloak = 23 })
  eq(svo.serverprios.defences[svo.defs.mode].cloak, 23, "this test's premise: the player's list is taken")
  g.auto()
  eq(svo.conf.serverprios, "auto", "a defence list svof took settles the login check")

  -- a refusal from before a reconnect says nothing after it
  g, svo, sk = differs()
  g.mode("auto")
  g.login()
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.defences()
  g.said("")
  sk.serverprios_keepsvof()
  sk.serverdefs_keepsvof("normal")
  eq(g.said(SETTLED), 0, "a refusal before a reconnect doesn't send the player to auto after it")

  -- a command that waits longer than svof's first look
  g, svo, sk = differs()
  g.sent()
  sk.priopending = { { what = "curing priority asthma 3", queue = "normal" } }
  g.mode("auto")
  sk.priopendingtimer = nil
  g.w.advance(1)
  check("svof keeps waiting while the command does", not g.sent(true):find("curing priority list", 1, true))
  sk.priopending = {}
  g.w.advance(1)
  check("and asks after it", g.sent(true):find("curing priority list", 1, true) ~= nil)
end

-- a second try while the lists are on their way: auto doesn't miss them
do
  local g = new_saving()
  g.login()
  g.w.advance(16)
  g.said("")
  g.mode("auto")
  g.mode("auto")
  eq(g.svo.conf.serverprios, "auto", "this test's premise: the second try goes to auto")
  g.w.advance(16)
  eq(g.said("The game didn't list your serverside priorities"), 0, "auto doesn't say the lists are missing")
  -- and custom starts with nothing to settle
  g.mode("custom")
  g.w.advance(16)
  g.auto()
  eq(g.svo.conf.serverprios, "auto", "nor does the old difference refuse the next switch")
end

-- a failed write first, then a login that differs, within the minute
do
  local g = new_saving()
  g.broken = "open"
  g.auto()
  g.broken = nil
  g.login()
  g.auto()
  eq(g.svo.conf.serverprios, "custom", "a refusal for another reason isn't the player's word on the game's numbers")
  eq(g.saves(), 0, "and saves nothing")
end

-- the login check: which refusals leave a way on, and which come again
do
  -- when the lists never come
  local g = new_saving()
  g.login()
  g.w.advance(16)
  g.auto()
  g.w.advance(61)
  g.said("")
  g.auto()
  eq(g.svo.conf.serverprios, "custom", "a try over a minute after that refusal is a first try")
  eq(g.saves(), 0, "and saves nothing")
  g.said("")
  g.w.advance(61)
  g.auto()
  eq(g.said("To save Svof's and go to auto anyway, use"), 1, "the refusal says a second try saves svof's")
  g.broken = "open"
  g.auto()
  eq(g.svo.conf.serverprios, "custom", "this test's premise: a second try that can't save is refused")
  g.auto()
  eq(g.svo.conf.serverprios, "auto", "but the next goes ahead though it still can't")
end
do
  -- the login's defence list never came
  local g = new_saving()
  g.login()
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.w.advance(16)
  g.svo.sk.serverprios_keepsvof()
  g.auto()
  eq(g.svo.conf.serverprios, "custom", "with only the defence list missing, leaving is refused once")
end
do
  -- a second login in the same Mudlet session
  local g = new_saving()
  local sk = g.svo.sk
  for login = 1, 2 do
    g.login()
    g.sent(true)
    g.answer(LIST_SLOW, LIST_PLAIN)
    g.defences()
    g.w.advance(16)
    if login == 1 then sk.serverprios_keepsvof() end
    sk.serverdefs_keepsvof("normal")
  end
  g.auto()
  eq(g.svo.conf.serverprios, "custom", "a second login's differences need a choice again")
end
do
  -- this tick's queues
  for _, queue in ipairs({"affqueue", "affqueueslow", "defqueue", "defqueueslow"}) do
    local g = new_saving()
    local sk = g.svo.sk
    g.svo.serverprios.offer = true
    g.svo.serverprios.saves = {"gone"}
    sk.serverread.defasked = nil
    g.said("")
    sk[queue] = { "asthma 3" }
    sk.serverprios_offerrestore()
    eq(g.said("aren't in ./svo/serverprios anymore"), 0, "the offer waits for " .. queue)
    sk[queue] = {}
  end
end
do
  -- the warning with no numbers
  local g = new_saving()
  g.svo.serverprios.normal, g.svo.serverprios.slowcuring = {}, {}
  g.said("")
  g.svo.sk.serverprios_warnauto()
  eq(g.said("use the command twice within a minute"), 1, "without numbers the warning says it takes two tries")
end

-- the links wait for the commands auto queued, as the game would confirm
-- those over the restored numbers
do
  local g = new_saving()
  local sk = g.svo.sk
  g.auto()
  g.pass(20)
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW_DEFAULTS, LIST_DEFAULTS)
  g.pass(20)
  g.offered()
  g.svo.serverprios.offer = true
  sk.priopending[1] = { what = "curing priority asthma 3", queue = "normal" }
  sk.serverprios_offerrestore()
  g.pass(3)
  eq(#g.offered(), 0, "no link while a command waits")
  sk.priopending = {}
  g.w.advance(1.5)
  sk.serverprios_offerrestore()
  eq(#g.offered(), 0, "nor right after the last one went out")
  g.pass(4)
  eq(#g.offered(), 1, "and then the link comes, once")
end

-- a session that began in custom with serverside off
do
  local g = new_saving()
  g.svo.conf.serverside = false
  g.svo.sk.serverprios_login()
  g.svo.conf.serverside = true
  g.auto()
  eq(g.saves(), 1, "custom at login with serverside off still saves on leaving")
end

-- a second try that fails, from a script
do
  local g = new_saving()
  g.broken = "open"
  g.svo.config.set("serverprios", "auto")
  g.said("")
  g.svo.config.set("serverprios", "auto")
  eq(g.svo.conf.serverprios, "auto", "a second try goes to auto")
  eq(g.said("Going to auto without a save"), 1, "and says so though it's muted")
end

-- the messages, the order of the links, and the offer of an earlier save
do
  local g = new_saving()
  local svo = g.svo
  svo.conf.paused = true
  g.said("")
  svo.sk.serverprios_warnauto()
  eq(g.said("turns the game's affliction curing"), 1, "while paused, the warning doesn't say it turns curing on")
  svo.conf.paused = false
  g.auto()
  eq(g.said("Svof offers to restore them when you go back to custom"), 1, "the save message promises the offer")
  g.custom()
  g.auto()
  local links = g.custom()
  eq((links[1] or ""):match('"(.-)"'), svo.serverprios.saves[1], "the newest save comes first")
  g.auto()
  check("the offer of an earlier save is stored", g.files["./svo/config/serverprios"]:find("offer=true", 1, true) ~= nil)
  g.custom()
  svo.sk.serverprios_import(svo.serverprios.saves[2])
  local saves = g.saves()
  svo.serverprios.stackignore.unweavingbody[3] = true
  g.auto()
  eq(g.saves(), saves + 1, "a change to the ignored stacks alone is saved")
end

-- ===== svof's own sends aren't the player's edits =====

do
  local g = new_custom()
  local svo = g.svo
  local p = svo.serverprios.normal.paralysis
  eq(p, 2, "this test's premise: paralysis is the player's 2")

  -- an ignore that comes off before the game answers it
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  local sent = g.sent()
  check("an ignore on and off at once sends both", sent:find(" paralysis 26 paralysis 2", 1, true) ~= nil, sent)
  g.confirm("paralysis", 26)
  eq(svo.serverprios.normal.paralysis, 2, "svof's 26, confirmed after the ignore came off, isn't the player's")
  g.confirm("paralysis", 2)
  eq(svo.serverprios.normal.paralysis, 2, "and svof's own 2 changes nothing")
  eq(any_affliction(g.sent()), nil, "neither confirmation is answered")

  -- an ignore that comes off and goes on again before the game answers
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.sent()
  g.confirm("paralysis", 26)
  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.sent()
  g.confirm("paralysis", 2)
  eq(any_affliction(g.sent()), nil, "svof's own 2, with its 26 still on the way, isn't answered with 26")
  g.confirm("paralysis", 26)
  eq(svo.serverprios.normal.paralysis, 2, "the table keeps the player's number")
  eq(any_affliction(g.sent()), nil, "and nothing more is sent")

  -- the player's edit lands between svof's send and its confirmation
  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  sent = g.sent()
  check("coming off ignore sends the player's number", sets(sent, "paralysis", 2), sent)
  g.confirm("paralysis", 7)
  eq(svo.serverprios.normal.paralysis, 7, "the player's edit is taken")
  eq(any_affliction(g.sent()), nil, "and not answered while svof's send is on its way")
  g.confirm("paralysis", 2)
  eq(svo.serverprios.normal.paralysis, 7, "svof's own send landing after it doesn't undo it")
  sent = g.sent()
  check("and the game gets the player's number back", sets(sent, "paralysis", 7), sent)
  g.confirm("paralysis", 7)
  eq(any_affliction(g.sent()), nil, "which settles it")
end

do
  -- the game takes blind and confirms it as blindness
  local g = new_custom()
  g.svo.serverprios.normal.blindness = 5
  g.sk.serverprios_send()
  local sent = g.sent()
  check("blindness is sent as blind", sets(sent, "blind", 5) and not sent:find(" blindness ", 1, true), sent)
  g.confirm("blindness", 5)
  eq(any_affliction(g.sent()), nil, "and its confirmation as blindness is svof's own")
end

do
  -- sends that are never confirmed stop waiting
  for _, late in ipairs({ false, true }) do
    local g = new_custom()
    local svo = g.svo
    svo.setignore("asthma", true)
    svo.signals["svo ignore changed"]:emit("asthma")
    svo.unsetignore("asthma")
    svo.signals["svo ignore changed"]:emit("asthma")
    g.sent()
    if late then g.w.advance(61) end
    g.confirm("asthma", 26)
    if late then
      eq(svo.serverprios.normal.asthma, 26, "a minute on, a 26 svof doesn't keep is the player's")
    else
      eq(svo.serverprios.normal.asthma, 4, "within a minute, the 26 svof sent is svof's")
    end
  end
end

-- ===== the check at login =====

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  g.confirm("unweavingmind(2)", 6)
  g.model.apply(g.sent())
  g.model.sets.normal["unweavingmind(2)"] = 6

  g.login()
  local sent = g.sent(true)
  check("login asks for both lists", select(2, sent:gsub("curing priority list", "")) == 2, sent)
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  eq(sk.serverread.asked, nil, "svof stops waiting")
  check("lists that match say nothing", not g.echoed("aren't the ones Svof has"))
  eq(any_affliction(g.sent()), nil, "and send nothing")

  -- changed from another client while svof was away
  g.model.sets.normal.paralysis = 5
  g.model.sets.normal["unweavingmind(2)"] = nil
  g.model.sets.slowcuring.daeggerimpale = 3
  g.model.sets.normal.newaff = 4
  g.login()
  g.sent(true)
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  check("differences are shown", g.echoed("aren't the ones Svof has"))
  check("a changed number", g.echoed("normal set: paralysis is 5 in the game and 2 in Svof."))
  check("a stack entry the game lost", g.echoed("normal set: unweavingmind(2) is missing in the game and 6 in Svof."))
  check("an affliction svof cures that the game would cure too",
    g.echoed("slowcuring set: daeggerimpale is 3 in the game and 26 in Svof."))
  check("an entry svof doesn't have", g.echoed("normal set: newaff is 4 in the game and missing in Svof."))
  check("svof's own 26 isn't a difference", not g.echoed("impaled is"))
  check("one link keeps the game's", g.linked("svo.sk.serverprios_keepgame()"))
  check("one sends svof's", g.linked("svo.sk.serverprios_keepsvof()"))
  eq(svo.serverprios.normal.paralysis, 2, "nothing changes until one is chosen")
  eq(any_affliction(g.sent()), nil, "and nothing is sent")

  sk.serverprios_keepsvof()
  sent = g.sent()
  check("sending svof's sends the changed number", sets(sent, "paralysis", 2), sent)
  check("the lost stack entry", sets(sent, "unweavingmind2", 6), sent)
  check("and 26 for what svof cures", sets(sent, "daeggerimpale", 26), sent)
  check("but not what already matches", not sent:find(" icebound ", 1, true), sent)
  eq(svo.serverprios.normal.newaff, 4, "an entry only the game had goes into the table")
  g.model.apply(sent)

  g.login()
  g.sent(true)
  g.w.echoes = {}
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  check("after that, the next login matches", not g.echoed("aren't the ones Svof has"))
end

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  g.model.sets.normal.paralysis = 5
  g.model.sets.normal.daeggerimpale = 3
  g.login()
  g.sent(true)
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  sk.serverprios_keepgame()
  eq(svo.serverprios.normal.paralysis, 5, "keeping the game's takes its number")
  eq(svo.serverprios.normal.daeggerimpale, 3, "for an affliction svof cures, too, kept for later")
  local sent = g.sent()
  check("which goes back to 26 in the game", sets(sent, "daeggerimpale", 26), sent)
  check("and nothing else is sent", not sent:find(" paralysis ", 1, true), sent)
end

do
  -- custom chosen with serverside off has no numbers to compare
  local g = new_game()
  g.svo.conf.serverside = false
  g.mode("custom")
  g.svo.conf.serverside = true
  g.sent()
  g.svo.logging_in = true
  g.svo.signals.changecuring:emit()
  g.svo.logging_in = false
  g.svo.signals.changecuring:emit()
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  eq(g.count("normal"), 131, "login with no numbers yet takes the game's")
  check("as the switch to custom does", g.echoed("Took your serverside priorities from the game"))
end

do
  -- in auto mode, login asks for nothing
  local g = new_game()
  g.sent()
  g.svo.logging_in = true
  g.svo.signals.changecuring:emit()
  g.svo.logging_in = false
  g.svo.signals.changecuring:emit()
  local sent = g.sent(true)
  check("auto: login asks for no list", not sent:find("curing priority list", 1, true), sent)
end

-- ===== tactical swaps: pva, avs, pvd =====

do
  local g = new_game()
  g.sent()
  g.sk.serverprios_toggle("pva")
  eq(any_affliction(g.sent()), nil, "auto: pva sends no server number of its own")
  eq(g.svo.serverprios.toggles, nil, "and isn't kept")
end

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  -- a list read replaces the table, so it is looked up each time
  local function N() return svo.serverprios.normal end
  eq(N().paralysis .. " " .. N().asthma .. " " .. N().darkshade, "2 4 25", "this test's premise: paralysis 2, asthma 4, darkshade 25")

  sk.serverprios_toggle("pva")
  local sent = g.sent()
  check("pva swaps the server's numbers of paralysis and asthma", sets(sent, "paralysis", 4) and sets(sent, "asthma", 2), sent)
  check("in both sets", select(2, sent:gsub(" paralysis 4", "")) == 2, sent)
  eq(table.concat(svo.serverprios.toggles, " "), "pva", "and keeps it on, to survive a restart")
  eq(N().paralysis, 2, "the table keeps the player's numbers")
  g.model.apply(sent)
  g.confirm("paralysis", 4)
  g.confirm("asthma", 2)
  eq(N().paralysis .. " " .. N().asthma, "2 4", "svof's own swap, confirmed, isn't the player's")
  eq(any_affliction(g.sent()), nil, "and isn't answered")

  -- a list the player asks for while the swap is on
  g.lines(g.model.list("normal"))
  eq(N().paralysis .. " " .. N().asthma, "2 4", "a list read meanwhile leaves the player's numbers")

  -- the login check expects the swap
  g.login()
  g.sent(true)
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  check("the login check expects the swaps that are on", not g.echoed("aren't the ones Svof has"))

  -- a later swap moves what the earlier one left
  sk.serverprios_toggle("pvd")
  sent = g.sent()
  check("pvd after pva swaps paralysis's new number with darkshade's",
    sets(sent, "paralysis", 25) and sets(sent, "darkshade", 4) and not sent:find(" asthma ", 1, true), sent)
  eq(table.concat(svo.serverprios.toggles, " "), "pva pvd", "in the order they went on")
  g.model.apply(sent)

  -- the player's edit of a swapped entry is the player's number
  g.confirm("asthma", 9)
  eq(N().asthma, 9, "an edit of a swapped entry goes into the table")
  check("svof says where it keeps it", g.echoed("asthma's serverside number is 9, and Svof keeps it at 2"))
  sent = g.sent()
  check("and the game keeps the swap, with the new number on the other side",
    sets(sent, "asthma", 2) and sets(sent, "darkshade", 9), sent)
  g.model.apply(sent)

  sk.serverprios_toggle("pva")
  sent = g.sent()
  check("pva off gives paralysis darkshade's number, as pvd alone does",
    sets(sent, "paralysis", 25) == false and sets(sent, "asthma", 9) and sets(sent, "darkshade", 2), sent)
  eq(table.concat(svo.serverprios.toggles, " "), "pvd", "and leaves pvd on")
  g.model.apply(sent)
  sk.serverprios_toggle("pvd")
  sent = g.sent()
  check("with both off, each has its own number", sets(sent, "paralysis", 2) and sets(sent, "darkshade", 25), sent)
  eq(#svo.serverprios.toggles, 0, "and nothing stays on")
end

do
  -- swaps that are on, kept at a restart: the game has them, and the table
  -- doesn't take them as the player's
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  sk.serverprios_toggle("avs")
  g.model.apply(g.sent())
  g.model.sets.normal.prone = 5
  g.login()
  g.sent(true)
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  check("only the real difference is shown", g.echoed("prone is 5") and not g.echoed("slickness is"))
  sk.serverprios_keepgame()
  eq(svo.serverprios.normal.slickness .. " " .. svo.serverprios.normal.impatience, "3 7",
    "keeping the game's doesn't take the swapped numbers as the player's")
  eq(svo.serverprios.normal.prone, 5, "and takes the player's change")
  eq(any_affliction(g.sent()), nil, "with nothing to send")
end

-- ===== dazzled, which the game's list can lack =====

do
  -- svof's since an update, with nothing in the list to say the game cures it too
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function login()
    g.model.sets.normal.dazzled, g.model.sets.slowcuring.dazzled = nil, nil
    g.login()
    g.sent(true)
    g.answer(g.model.list("slowcuring"), g.model.list("normal"))
    return g.sent()
  end
  local function in_both(sent, number)
    local _, n = sent:gsub("curing priority[^\n]* dazzled " .. number .. "%f[%D]", "")
    return n == 2
  end
  svo.serverignore.dazzled = true
  check("left to the game, dazzled isn't sent at login", not login():find("dazzled", 1, true))
  svo.serverignore.dazzled = false
  local sent = login()
  check("svof's own dazzled goes to 26 in both sets at login", in_both(sent, 26), sent)

  -- handed back after another login, it gets a number again
  svo.serverignore.dazzled = true
  sk.serverprios_refresh("dazzled")
  sent = g.sent()
  check("given back to the game, it gets a number in both sets",
    in_both(sent, sk.autoserverprios("normal").dazzled), sent)

  -- with another difference, answered with svof's numbers once the game has
  -- confirmed the 26, which isn't the player's number
  svo.serverignore.dazzled = false
  g.model.sets.normal.prone = 5
  -- one the list has at 26 and the table lacks, as after an older export
  local listed = "daeggerimpale"
  svo.serverignore[listed] = false
  svo.serverprios.normal[listed], g.model.sets.normal[listed] = nil, 26
  login()
  g.confirm("dazzled", 26)
  sk.serverprios_keepsvof()
  g.sent()
  local auto = sk.autoserverprios("normal")
  eq(svo.serverprios.normal.dazzled, auto.dazzled, "svof's 26 for dazzled isn't taken as the player's")
  svo.serverignore.dazzled = true
  sk.serverprios_refresh("dazzled")
  sent = g.sent()
  check("and given back after that, it gets a number too",
    in_both(sent, sk.autoserverprios("normal").dazzled), sent)
  svo.serverignore[listed] = true
  sk.serverprios_refresh(listed)
  sent = g.sent()
  check("as one the list has does", sets(sent, listed, auto[listed]), sent)
end

-- ===== autoslick in server numbers =====

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.autoslick = true
  local function N() return svo.serverprios.normal end
  check("this test's premise: paralysis is before asthma", N().paralysis < N().asthma)

  svo.affl.slickness, svo.affl.asthma = {}, {}
  sk.serverprios_autoslick()
  eq(any_affliction(g.sent()), nil, "asthma and slickness alone don't need it")

  svo.affl.anorexia = {}
  sk.serverprios_autoslick()
  local sent = g.sent()
  check("with a third, asthma goes first", sets(sent, "asthma", 1), sent)
  check("and what was first makes room", sets(sent, "aeon", 2) and sets(sent, "icebound", 2), sent)
  check("in both sets", select(2, sent:gsub(" asthma 1", "")) == 2, sent)
  check("svof says so", g.echoed("the server cures asthma first"))
  g.model.apply(sent)
  g.confirm("asthma", 1)
  g.confirm("aeon", 2)
  eq(N().asthma .. " " .. N().aeon, "4 1", "svof's own numbers aren't the player's")

  sk.serverprios_autoslick()
  eq(any_affliction(g.sent()), nil, "nothing more while it holds")

  svo.affl.slickness = nil
  sk.serverprios_autoslick()
  sent = g.sent()
  check("without slickness, asthma gets its number back", sets(sent, "asthma", 4) and sets(sent, "aeon", 1), sent)
  check("and svof says so", g.echoed("Gave asthma its serverside number back"))

  -- vconfig autoslick off while it holds
  svo.affl.slickness = {}
  sk.serverprios_autoslick()
  g.sent()
  svo.conf.autoslick = false
  svo.signals["svo config changed"]:emit("autoslick")
  sent = g.sent()
  check("turning autoslick off gives the number back", sets(sent, "asthma", 4), sent)
end

do
  -- asthma already before paralysis and impatience
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.autoslick = true
  -- in both sets, since autoslick goes by each set's own numbers
  g.confirm("asthma", 1)
  g.line(SWITCH_SLOW)
  g.confirm("asthma", 1)
  g.line(SWITCH_NORMAL)
  g.sent()
  svo.affl.slickness, svo.affl.asthma, svo.affl.anorexia = {}, {}, {}
  sk.serverprios_autoslick()
  -- asthma ties with aeon at 1, but paralysis and impatience are after it
  eq(any_affliction(g.sent()), nil, "asthma before paralysis and impatience needs nothing")
  eq(next(sk.serverslick), nil, "and autoslick stays off")
end

-- ===== one stack ignored: vignore <aff> <count> =====

-- runs the vignore alias as Mudlet would, with what its pattern matched
local VIGNORE
do
  local f = assert(io.open("src/aliases/svo (aliases, triggers)/svo/Ignore things/Toggle_ignore_things.lua", "r"))
  VIGNORE = f:read("*a")
  f:close()
  local j = assert(io.open("src/aliases/svo (aliases, triggers)/svo/Ignore things/aliases.json", "r"))
  local json = j:read("*a")
  j:close()
  check("vignore's pattern takes a count", json:find('"regex": "^vignore (\\\\w+)(?: (\\\\d+))?$"', 1, true) ~= nil)
end
local function vignore(g, aff, count)
  g.w.env.matches = { "vignore " .. aff .. (count and (" " .. count) or ""), aff, count and tostring(count) or nil }
  g.w.run(VIGNORE, "vignore")
end

do
  local g = new_game()
  g.sent()
  vignore(g, "unweavingmind", 2)
  eq(any_affliction(g.sent()), nil, "auto: a stack can't be ignored")
  check("and svof says only custom mode does it", g.echoed("Only serverside can ignore one stack"))
end

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  check("this test's premise: the server cures unweavingmind", svo.serverignore.unweavingmind == true)
  eq(N()["unweavingmind(2)"], nil, "and the game has no number for its stack 2")

  vignore(g, "paralysis", 2)
  check("an affliction svof doesn't count is refused", g.echoed("Svof doesn't count stacks of paralysis"))
  vignore(g, "unweavingmind", 1)
  check("stack 1 is refused, being the plain entry", g.echoed("Stack 1 is unweavingmind's plain entry"))
  svo.serverignore.unweavingmind = false
  vignore(g, "unweavingmind", 2)
  check("one svof cures itself is refused", g.echoed("Svof cures unweavingmind itself"))
  svo.serverignore.unweavingmind = true
  eq(any_affliction(g.sent()), nil, "and none of those sends anything")

  vignore(g, "unweavingmind", 2)
  local sent = g.sent()
  check("vignore with a count puts that stack at 26", sets(sent, "unweavingmind2", 26), sent)
  check("in both sets", select(2, sent:gsub(" unweavingmind2 26", "")) == 2, sent)
  check("and leaves the plain entry", not sent:find(" unweavingmind ", 1, true), sent)
  eq(svo.ignore.unweavingmind, nil, "it isn't an ignore of the whole affliction")
  g.model.apply(sent)
  g.confirm("unweavingmind(2)", 26)
  eq(N()["unweavingmind(2)"], nil, "svof's 26 isn't the player's number")

  svo.show_ignore()
  check("vshow ignore lists it", g.echoed("unweavingmind (stack 2)"))
  check("with a link to remove it", g.linked('svo.sk.serverprios_stackignore("unweavingmind", 2)'))

  -- the plain entry changes while the stack is ignored
  g.confirm("unweavingmind", 9)
  g.model.sets.normal.unweavingmind = 9
  eq(N().unweavingmind, 9, "an edit of the plain entry is the player's")
  eq(any_affliction(g.sent()), nil, "and the ignored stack stays at 26")

  -- the whole affliction ignored as well, and then not
  svo.setignore("unweavingmind", true)
  svo.signals["svo ignore changed"]:emit("unweavingmind")
  sent = g.sent()
  check("a whole ignore puts the plain entry at 26 too", sets(sent, "unweavingmind", 26), sent)
  g.model.apply(sent)
  g.confirm("unweavingmind", 26)
  svo.unsetignore("unweavingmind")
  svo.signals["svo ignore changed"]:emit("unweavingmind")
  sent = g.sent()
  check("off again, the plain entry gets its number", sets(sent, "unweavingmind", 9), sent)
  check("and the stack ignore holds", not sent:find("unweavingmind2", 1, true), sent)
  g.model.apply(sent)
  g.confirm("unweavingmind", 9)

  -- the login check expects the ignored stack
  g.login()
  g.sent(true)
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  check("the login check expects an ignored stack", not g.echoed("aren't the ones Svof has"))

  vignore(g, "unweavingmind", 2)
  sent = g.sent()
  check("vignore again gives the stack the plain entry's number", sets(sent, "unweavingmind2", 9), sent)
  check("and says so", g.echoed("The server cures unweavingmind at 2 stacks again"))
  g.model.apply(sent)
  g.confirm("unweavingmind(2)", 9)
  eq(N()["unweavingmind(2)"], nil, "the entry svof made still isn't the player's")

  g.confirm("unweavingmind", 11)
  g.model.sets.normal.unweavingmind = 11
  sent = g.sent()
  check("the entry svof made follows the plain one", sets(sent, "unweavingmind2", 11), sent)
  g.model.apply(sent)

  -- a list read doesn't take the entry svof made as the player's
  g.lines(g.model.list("normal"))
  eq(N()["unweavingmind(2)"], nil, "a list read leaves the entry svof made out of the table")
  g.w.echoes = {}
  g.login()
  g.sent(true)
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  check("and the login check still matches", not g.echoed("aren't the ones Svof has"))
end

do
  -- a stack the player gave a number, and the game's limit
  local g = new_custom()
  local svo = g.svo
  g.confirm("unweavingmind(2)", 6)
  g.sent()
  vignore(g, "unweavingmind", 2)
  local sent = g.sent()
  check("a stack with the player's number goes to 26", sets(sent, "unweavingmind2", 26), sent)
  vignore(g, "unweavingmind", 2)
  sent = g.sent()
  check("and gets the player's number back", sets(sent, "unweavingmind2", 6), sent)

  vignore(g, "unweavingmind", 9)
  g.sent()
  g.line("The unweavingmind affliction can only have up to 5 stacks.")
  eq(svo.serverprios.stackignore, nil, "a stack past the game's limit stops being ignored")
  check("and svof says why", g.echoed("can only have up to 5 stacks, so Svof stopped ignoring stack 9"))
  vignore(g, "unweavingmind", 7)
  check("then a stack past it is refused", g.echoed("unweavingmind can only have up to 5 stacks."))
  eq(svo.serverprios.stackignore, nil, "without being ignored")

  -- the switch to auto
  vignore(g, "unweavingmind", 3)
  g.sent()
  g.mode("auto")
  sent = g.sent()
  eq(svo.serverprios.stackignore, nil, "auto mode drops the stack ignores")
  check("and gives the set that isn't reset the plain entry's number",
    sent:find("curingset switch slowcuring\ncuring priority[^\n]* unweavingmind3 25", 1) ~= nil, sent)
  check("and says the server cures every stack again", g.echoed("the server cures every stack again"))
end

-- ===== warnings =====

local function echoes(g, text)
  local n = 0
  for _, e in ipairs(g.w.echoes) do
    if e:find(text, 1, true) then n = n + 1 end
  end
  return n
end

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk

  -- the game's names: gamename, else the one GMCP reports. svof's own
  -- afflictions have neither, and no priority in the game
  local toserver = sk.serverprionames()
  eq(toserver.sleep, "sleeping", "sleep goes by its GMCP name, sleeping, which the game lists")
  eq(toserver.galed, "airfisted", "and galed by airfisted")
  eq(toserver.blindaff, "blindness", "a gamename comes first")
  eq(toserver.paradox, nil, "paradox, not an affliction in the game, has no server name")
  eq(toserver.insomnia, nil, "nor does insomnia, which GMCP doesn't report as svof's")
  eq(toserver.hoisted, nil, "nor hoisted")
  check("so the switch finds no name the list lacks", not g.echoed("priority list doesn't have"))

  -- nothing cures it
  check("this test's premise: the server cures paralysis", svo.serverignore.paralysis == true)
  -- the captured list has latched, blindness and deafness at 26, which svof
  -- leaves to the server in this setup
  check("the switch warns for a 26 the server is meant to cure",
    g.echoed("latched is at 26 in the normal and slowcuring sets, so nothing cures it"))
  local n0 = echoes(g, "so nothing cures it")
  check("but not for paralysis, which has a number", not g.echoed("paralysis is at 26"))
  g.confirm("paralysis", 26)
  check("26 on an affliction the server cures warns that nothing cures it",
    g.echoed("paralysis is at 26 in the normal set, so nothing cures it"))
  check("with a link to give it a number", g.linked('svo.sk.serverprios_givenumber("paralysis")'))
  check("and one to let svof cure it", g.linked('svo.unsetserverignore("paralysis")'))
  eq(any_affliction(g.sent()), nil, "the warning changes no number by itself")
  g.confirm("paralysis", 26)
  eq(echoes(g, "so nothing cures it"), n0 + 1, "and says it once for each change")

  sk.serverprios_givenumber("paralysis")
  local sent = g.sent()
  local auto = sk.autoserverprios("normal").paralysis
  eq(svo.serverprios.normal.paralysis, auto, "the link gives it auto mode's number")
  check("and sends it", sets(sent, "paralysis", auto), sent)
  g.confirm("paralysis", auto)
  g.confirm("paralysis", 26)
  eq(echoes(g, "so nothing cures it"), n0 + 2, "26 again is a new change, and warns again")

  svo.serverignore.paralysis = false
  svo.signals["svo serverignore changed"]:emit("paralysis")
  g.sent()
  svo.serverignore.paralysis = true
  svo.signals["svo serverignore changed"]:emit("paralysis")
  g.sent()
  eq(echoes(g, "so nothing cures it"), n0 + 3, "so is the server curing it again after svof did")

  -- svof keeps it at 26, and the player gave it a number
  g.confirm("impaled", 3)
  check("a number for an affliction svof cures says it's kept",
    g.echoed("Svof cures impale itself, so the server keeps impaled at 26. Your 3 is saved"))
  check("with a link to let serverside cure it", g.linked('svo.setserverignore("impale")'))
  svo.setignore("asthma", true)
  svo.signals["svo ignore changed"]:emit("asthma")
  g.sent()
  g.confirm("asthma", 26)
  g.confirm("asthma", 5)
  check("and for one svof ignores", g.echoed("asthma is ignored, so the server keeps asthma at 26. Your 5 is saved"))
  check("with a link to stop ignoring it", g.linked('svo.toggle_ignore("asthma")'))
  eq(echoes(g, "so nothing cures it"), n0 + 3, "an ignored affliction at 26 isn't one nothing cures")

  -- a reset list has neither blindness nor deafness, and the game still has them
  g.line(RESET)
  g.sent(true)
  g.answer(LIST_SLOW, LIST_DEFAULTS)
  local lacking = false
  for _, e in ipairs(g.w.echoes) do
    if e:find("priority list doesn't have", 1, true) and e:find("blindness", 1, true) then lacking = true end
  end
  check("blindness missing from a reset list isn't a name svof has wrong", not lacking)
end

do
  -- an affliction left to the server that the game's list doesn't have
  local g = new_game()
  g.svo.serverignore.galed = true
  g.sent()
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  check("one left to the server that the list lacks is named, with its game name",
    g.echoed("Svof leaves galed (airfisted) to serverside, but the game's priority list doesn't have it"))
  check("with how to have svof cure it", g.echoed("To have Svof cure it instead, use vshow serverside."))
  g.svo.logging_in = true
  g.svo.signals.changecuring:emit()
  g.svo.logging_in = false
  g.svo.signals.changecuring:emit()
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  eq(echoes(g, "priority list doesn't have"), 1, "and says so once a session")
end

-- ===== svof's list commands with server at the end =====

local ALIASES = "src/aliases/svo (aliases, triggers)/svo/"
local function readfile(path)
  local f = assert(io.open(path, "r"))
  local s = f:read("*a")
  f:close()
  return s
end
local ALIAS = {
  vset = readfile(ALIASES .. "Set_an_affliction_priority.lua"),
  vswap = readfile(ALIASES .. "Swap_affliction_priorities.lua"),
  vswapslow = readfile(ALIASES .. "Swap_slow_mode_affliction_priorities.lua"),
  vcleargaps = readfile(ALIASES .. "Clear_all_gaps_in_a_prio_mode.lua"),
  vp = readfile(ALIASES .. "Show_priority_lists.lua"),
  vimportprio = readfile(ALIASES .. "Import_prios.lua"),
}
do
  local json = readfile(ALIASES .. "aliases.json")
  for _, pattern in ipairs({
    '"^vset (\\\\w+)(?: (\\\\w+))? (\\\\d+)( server)?$"',
    '"^vswapslow (\\\\w+) (\\\\w+)( server)?$"',
    '"^vcleargaps (\\\\w+)( server)?$"',
    '"^(?:vshowprios|vp) (\\\\w+)(?: (slowcuring))?$"',
    '"^vimportprio(?: (?!server$)(\\\\w+))?( server)?$"',
  }) do
    check("the alias pattern " .. pattern .. " takes server", json:find(pattern, 1, true) ~= nil)
  end
end
-- runs an alias with what its pattern matched, nil for a group that didn't
local function alias(g, name, ...)
  g.w.env.matches = { name, ... }
  g.w.run(ALIAS[name], name)
end

do
  local g = new_game()
  g.sent()
  alias(g, "vset", "paralysis", nil, "3", " server")
  eq(any_affliction(g.sent()), nil, "auto: vset server sends nothing")
  check("and says custom mode does it", g.echoed("To set them yourself, use vconfig serverprios custom"))
  g.sk.serverprios_show("normal")
  check("auto: vp serveraffs shows the numbers auto mode works out",
    g.echoed("The serverside affliction priorities Svof works out from its own lists, normal set:"))
end

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end

  alias(g, "vset", "paralysis", nil, "3", " server")
  local sent = g.sent()
  check("vset server sends the number", sets(sent, "paralysis", 3), sent)
  check("to the normal set alone", select(2, sent:gsub(" paralysis 3", "")) == 1
    and not sent:find("switch slowcuring\ncuring priority paralysis", 1, true), sent)
  eq(N().paralysis, 2, "and the table waits for the game to take it")
  g.confirm("paralysis", 3)
  eq(N().paralysis, 3, "the game's confirmation puts it in the table")
  check("and svof says so", g.echoed("paralysis is 3 in the normal set."))
  eq(any_affliction(g.sent()), nil, "with nothing sent back")

  alias(g, "vset", "paralysis", "slowcuring", "7", " server")
  sent = g.sent()
  check("vset slowcuring server goes to the slowcuring set",
    sent:find("curingset switch slowcuring\ncuring priority paralysis 7", 1, true) ~= nil, sent)

  alias(g, "vset", "blindaff", nil, "5", " server")
  sent = g.sent()
  check("svof's name for an affliction works, sent as the game takes it", sets(sent, "blind", 5), sent)

  alias(g, "vset", "unweavingmind2", nil, "6", " server")
  sent = g.sent()
  check("a stack entry goes as name and count", sets(sent, "unweavingmind2", 6), sent)
  g.confirm("unweavingmind(2)", 6)
  eq(N()["unweavingmind(2)"], 6, "and is the player's once confirmed")

  alias(g, "vset", "paralysis2", nil, "5", " server")
  check("a stack of one svof doesn't count is refused", g.echoed("Svof doesn't count stacks of paralysis"))
  alias(g, "vset", "hoisted", nil, "3", " server")
  check("so is a name the game's list lacks", g.echoed("the game's priority list has no hoisted"))
  alias(g, "vset", "paralysis", nil, "27", " server")
  check("and a number past 26", g.echoed("the game's numbers go from 1 to 26"))
  alias(g, "vset", "paralysis", "herb", "3", " server")
  check("and a balance in place of slowcuring", g.echoed("To set a serverside priority, use vset <name> <number> server"))
  eq(any_affliction(g.sent()), nil, "none of those sends anything")

  alias(g, "vset", "impale", nil, "4", " server")
  eq(N().impaled, 4, "a number for something svof keeps at 26 goes into the table at once")
  check("and says the server keeps 26", g.echoed("impaled is 4 in the normal set, and the server keeps it at 26 for now."))
  eq(any_affliction(g.sent()), nil, "sending nothing")

  -- the plain forms still edit svof's own lists, and say how to edit the server's
  alias(g, "vset", "paralysis", "herb", "3", nil)
  check("vset without server reminds how to edit the server's list", g.echoed("put server at the end"))
  alias(g, "vset", "asthma", "herb", "4", nil)
  eq(echoes(g, "put server at the end"), 1, "once a session")
  alias(g, "vset", "paralysis", nil, "3", nil)
  check("vset with no balance and no server asks which balance", g.echoed("Which balance?"))

  alias(g, "vcleargaps", "herb", " server")
  check("vcleargaps server is refused", g.echoed("Svof doesn't clear gaps on the server"))
end

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end

  alias(g, "vswap", "paralysis", "asthma", "server", nil)
  local sent = g.sent()
  check("vswap server swaps the two numbers", sets(sent, "paralysis", 4) and sets(sent, "asthma", 2), sent)
  g.confirm("paralysis", 4)
  g.confirm("asthma", 2)
  eq(N().paralysis .. " " .. N().asthma, "4 2", "and both are the player's once confirmed")
  check("which isn't pva: the table holds them", svo.serverprios.toggles == nil or #svo.serverprios.toggles == 0)

  alias(g, "vswapslow", "paralysis", "asthma", " server")
  sent = g.sent()
  check("vswapslow server swaps them in the slowcuring set",
    sent:find("curingset switch slowcuring\ncuring priority[^\n]* paralysis 4", 1) ~= nil, sent)

  -- vp serveraffs
  g.w.echoes, g.w.links = {}, {}
  g.model.sets.normal.paralysis, g.model.sets.normal.asthma = N().paralysis, N().asthma
  alias(g, "vp", "serveraffs", nil)
  g.lines(g.model.list("normal"))
  check("vp serveraffs shows the set", g.echoed("Your serverside affliction priorities, normal set:"))
  check("grouped by the game's number", g.echoed("   2: "))
  check("with why the game's number isn't the player's", g.echoed("impaled (svof cures it, yours " .. N().impaled .. ")"))
  check("and arrows that set the player's number", g.linked('^^ svo.sk.serverprios_arrow("normal", "paralysis", 3)')
    and g.linked('vv svo.sk.serverprios_arrow("normal", "paralysis", 5)'))
  g.w.echoes, g.w.links = {}, {}
  alias(g, "vp", "serveraffs", "slowcuring")
  g.lines(g.model.list("slowcuring"))
  check("vp serveraffs slowcuring shows that set", g.echoed("Your serverside affliction priorities, slowcuring set:"))
  check("with arrows for it", g.linked('svo.sk.serverprios_arrow("slowcuring", "paralysis",'))

  -- the ss aff column of vp
  eq(sk.serverprios_number("paralysis", "normal"), 4, "the ss aff column has the player's number")
  g.w.echoes = {}
  -- svof's intlen uses math.log10, which Mudlet's Lua 5.1 has and 5.2+ dropped
  local math_ = g.w.env.math
  if not math_.log10 then
    g.w.env.math = setmetatable({ log10 = function(x) return math.log(x, 10) end }, { __index = math_ })
  end
  svo.printorder("herb")
  local shown = false
  for _, e in ipairs(g.w.echoes) do
    if e:find("ss aff%s+4%) paralysis") then shown = true end
  end
  check("and vp herb shows it", shown)

  -- export and import
  svo.serverprios.toggles = { "pva" }
  local text = sk.serverprios_exporttext("mine")
  local loaded = assert(sk.serverprios_importtext(text))
  local same = true
  for _, set in ipairs({ "normal", "slowcuring" }) do
    for entry, number in pairs(svo.serverprios[set]) do
      if loaded[set][entry] ~= number then same = false end
    end
    for entry, number in pairs(loaded[set]) do
      if svo.serverprios[set][entry] ~= number then same = false end
    end
  end
  check("an export reads back to the same numbers", same)
  eq(table.concat(loaded.toggles, " "), "pva", "and the same swaps")
  svo.serverprios.toggles = {}
  g.sent()

  loaded.normal.prone = 9
  loaded.toggles = {}
  sk.serverprios_takeexport(loaded)
  sent = g.sent()
  eq(N().prone, 9, "an import is the player's")
  check("and sends what differs", sets(sent, "prone", 9), sent)
  check("but not what matches", not sent:find(" icebound ", 1, true), sent)

  local bad = sk.serverprios_importtext("normal = { paralysis = 30 }\nslowcuring = {}")
  eq(bad, nil, "an export with a number past 26 is refused")
  eq(sk.serverprios_importtext("normal = {}"), nil, "and one without both sets")
end

-- ===== the clickable lists =====

-- clicks a link: runs the code of the one with this text whose code has code
-- in it. False when nothing has printed one
local function click(g, text, code)
  for i = #g.w.links, 1, -1 do
    local l = g.w.links[i]
    if l:sub(1, #text + 1) == text .. " " and l:find(code, 1, true) then
      g.w.run(l:sub(#text + 2), "link")
      return true
    end
  end
  return false
end
-- drops what was printed, and gives what a call prints as one text
local function printed(g, f)
  g.w.echoes, g.w.links = {}, {}
  f()
  return table.concat(g.w.echoes)
end

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  local function up(entry, number) return ('svo.sk.serverprios_arrow("normal", "%s", %d)'):format(entry, number) end

  -- the whole list, in the game's shape
  local text = printed(g, function() sk.serverprios_show("normal") end)
  local lines, last = 0, 0
  for digits in text:gmatch("\n +(%d+): ") do
    local number = tonumber(digits)
    if number == last + 1 then lines = lines + 1 end
    last = number
  end
  eq(lines, 26, "the list has a line for each number, 1 to 26, in order")
  local arrows = {}
  for _, l in ipairs(g.w.links) do
    local entry = l:match('serverprios_arrow%("normal", "([^"]+)"')
    if entry then arrows[entry] = true end
  end
  local without, extra = {}, {}
  for entry in pairs(N()) do if not arrows[entry] then without[#without + 1] = entry end end
  for entry in pairs(arrows) do if not N()[entry] then extra[#extra + 1] = entry end end
  eq(table.concat(without, " "), "", "every one of the player's numbers has arrows")
  eq(table.concat(extra, " "), "", "and nothing else has")
  check("svof's own afflictions, such as hoisted, aren't on it", not text:find("hoisted", 1, true))
  -- the layout, a link's text included, in windows of these widths: what the
  -- window shows, where it wraps, and svof's own setting, whichever is least
  local env, echoLink = g.w.env, g.w.env.echoLink
  local function layout(shown, wrap, setting)
    env.getColumnCount = shown and function(name) return name == "main" and shown end or nil
    env.getWindowWrap = wrap and function(name) return name == "main" and wrap end or nil
    local screenwidth = svo.conf.screenwidth
    svo.conf.screenwidth = setting or screenwidth
    env.echoLink = function(t, code) env.echo(t) return echoLink(t, code) end
    local wide = printed(g, function() sk.serverprios_show("normal") end)
    env.echoLink, env.getColumnCount, env.getWindowWrap = echoLink, nil, nil
    svo.conf.screenwidth = screenwidth
    -- the longest line, where names start, the most of them on a line, and
    -- how many aren't after the one before in the alphabet
    local long, starts, most, unsorted, before = 0, {}, 0, 0, nil
    for l in wide:gmatch("\n(  [^\n]*)") do
      long = math.max(long, #l)
      if l:find("^ +%d+: ") then before = "" end
      local names = 0
      -- an arrow left out is blank
      local both = l:sub(7):gsub("  vv ", "^^vv "):gsub("%^%^   ", "^^vv ")
      for start, name in both:gmatch("()%^%^vv ([%a_]+[%(%d%)]*)") do
        starts[start - 1] = true
        names = names + 1
        if name < before then unsorted = unsorted + 1 end
        before = name
      end
      most = math.max(most, names)
    end
    return { long = long, starts = starts, most = most, unsorted = unsorted, text = wide,
      -- what is on it, wherever the lines break
      items = wide:gsub("%s+", " "):match("1: .*Affs at 26") }
  end
  for _, case in ipairs({ { 78, 100, nil, 78, 3 }, { 200, 78, nil, 78, 3 }, { 77, nil, nil, 77, 3 }, { nil, nil, nil, 100, 4 },
    { 200, 200, nil, 100, 4 }, { 200, 200, 150, 150, 6 }, { 60, 60, nil, 60, 2 } }) do
    local l = layout(case[1], case[2], case[3])
    local width, columns = case[4], case[5]
    local name = ("in a window of %d"):format(width)
    check("no line is too long " .. name, l.long <= width, l.long)
    eq(l.most, columns, "as many columns as fit " .. name)
    local wide, off = math.floor((width - 5) / columns), {}
    for start in pairs(l.starts) do if start % wide ~= 0 then off[#off + 1] = start end end
    eq(table.concat(off, " "), "", "every name starts a column " .. name)
    eq(l.unsorted, 0, "those on one number are in alphabetical order " .. name)
  end
  local narrow, normal = layout(10), layout(100)
  eq(narrow.most, 1, "a window too narrow for one column has one")
  check("and still lists everything", normal.items ~= nil and narrow.items == normal.items, narrow.items)
  -- Mudlet's answer for a window it can't find
  env.getColumnCount = function() return nil, "window not found" end
  check("a width Mudlet doesn't know is left out", pcall(sk.serverprios_show, "normal"))
  env.getColumnCount = nil

  -- a stack entry svof made has no arrows, and its name still starts a column
  sk.serverprios_stackignore("unweavingmind", 4)
  sk.serverprios_stackignore("unweavingmind", 4)
  g.sent()
  local line, start = nil, nil
  for l in layout(100).text:gmatch("[^\n]+") do
    start = l:find("unweavingmind(4) (follows unweavingmind)", 1, true)
    if start then line = l break end
  end
  check("this test's premise: the fourth stack follows the plain entry", line ~= nil)
  -- 23 is a column of a window of 100, 6 the number and 5 the arrows
  eq(start and (start - 1 - 6 - 5) % 23, 0, "an entry without arrows starts where the others do")
  svo.serverprios.stackignore = nil

  -- auto mode's list has no arrows at all, so no room is left for them
  svo.conf.serverprios = "auto"
  local auto = layout(78).text
  svo.conf.serverprios = "custom"
  check("auto's names start right after the number", auto:find("\n   1: %a") ~= nil, auto)
  local most = 0
  for l in auto:gmatch("\n( +%d+: [^\n]*)") do
    most = math.max(most, select(2, l:gsub("%b()", ""):gsub("%a+", "")))
  end
  check("and four fit where custom has three", most == 4, most)
  sk.serverprios_show("normal")
  check("an entry at 1 can't go up", not g.linked(up("icebound", 0)))
  check("the whole list doesn't claim the server's order on one number", text:find("not the order the server cures them in", 1, true) ~= nil)
  for entry, number in pairs(N()) do
    if number == 26 then check("nor one at 26 down: " .. entry, not g.linked(up(entry, 27))) end
  end

  -- a click
  eq(N().paralysis, 2, "this test's premise: paralysis is at 2")
  g.sent()
  g.w.echoes = {}
  check("paralysis has an arrow down", click(g, "vv", up("paralysis", 3)))
  text = table.concat(g.w.echoes)
  local sent = g.sent()
  check("a click sends the number at once", sets(sent, "paralysis", 3), sent)
  eq(select(2, sent:gsub("curing priority", "")), 1, "in one command")
  check("and shows the list again with it there, not confirmed yet", text:find("\n   3: [^\n]*paralysis %(sent%)") ~= nil, text)
  check("around it alone", text:find("\n   6: ") ~= nil and not text:find("\n   7: ", 1, true), text)
  check("with a link to the whole list", g.linked('... svo.sk.serverprios_show("normal")'))
  check("and without what the whole list says under it", not text:find("Affs at 26 are ignored", 1, true))
  text = printed(g, function() sk.serverprios_show("normal", "stupidity") end)
  local at = N().stupidity
  check("this test's premise: stupidity is in the middle", at > 5 and at < 22)
  check("the surroundings are as wide above as below", text:find(("\n  %2d: "):format(at - 3)) ~= nil
    and not text:find(("\n  %2d: "):format(at - 4)) and text:find(("\n  %2d: "):format(at + 3)) ~= nil
    and not text:find(("\n  %2d: "):format(at + 4)), text)
  eq(N().paralysis, 2, "while the table waits for the game")
  -- a second click before the game answers goes on from the first
  g.w.links = {}
  sk.serverprios_show("normal", "paralysis")
  check("the arrows go on from the number sent", click(g, "vv", up("paralysis", 4)))
  sent = g.sent()
  check("so a second click sends the next one", sets(sent, "paralysis", 4), sent)
  g.confirm("paralysis", 3)
  eq(N().paralysis, 2, "the first answer isn't where it ends up")
  g.confirm("paralysis", 4)
  eq(N().paralysis, 4, "the last one is")
  eq(any_affliction(g.sent()), nil, "and nothing is sent back")
  text = printed(g, function() sk.serverprios_show("normal", "paralysis") end)
  check("confirmed, it has no mark", text:find("paralysis", 1, true) ~= nil and not text:find("(sent)", 1, true), text)

  -- one the game never answers
  click(g, "^^", up("paralysis", 3))
  g.w.advance(61)
  text = printed(g, function() sk.serverprios_show("normal", "paralysis") end)
  check("a click the game never answers stops standing for the number",
    text:find("\n   4: [^\n]*paralysis") ~= nil and not text:find("(sent)", 1, true), text)
  g.sent()
  g.w.echoes = {}
  check("so the same arrow is there to click again", click(g, "^^", up("paralysis", 3)))
  sent = g.sent()
  check("and sends it again", sets(sent, "paralysis", 3), sent)
  eq(N().paralysis, 4, "without taking it as set")
  check("or saying so", not g.echoed("paralysis is 3 in the normal set"))
  -- twice on one arrow, before the game answers
  g.w.echoes = {}
  sk.serverprios_arrow("normal", "paralysis", 3)
  eq(any_affliction(g.sent()), nil, "a second click on the same arrow sends nothing more")
  eq(N().paralysis, 4, "and the table still waits for the game")
  check("and it still shows as sent", table.concat(g.w.echoes):find("paralysis (sent)", 1, true) ~= nil)
  g.confirm("paralysis", 3)
  eq(N().paralysis, 3, "until it answers")
  check("which is said once", g.echoed("paralysis is 3 in the normal set"))

  -- svof's own send of a number on its way, and the player clicks to it
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.sent()
  g.confirm("paralysis", 26)
  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  check("this test's premise: svof puts it back at 3", sets(g.sent(), "paralysis", 3))
  sk.serverprios_arrow("normal", "paralysis", 3)
  g.confirm("paralysis", 3)
  eq(N().paralysis, 3, "a click to a number svof has just sent is taken with it")
  eq(sk.serverprios_edits.normal.paralysis, nil, "and waits for nothing more")

  -- a click overtaken by one made while svof holds the entry elsewhere
  sk.serverprios_arrow("normal", "paralysis", 4)
  g.sent()
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.w.echoes = {}
  sk.serverprios_arrow("normal", "paralysis", 7)
  eq(N().paralysis, 7, "a click on something ignored moves the player's number")
  check("which the list shows", table.concat(g.w.echoes):find("paralysis (ignored, yours 7)", 1, true) ~= nil)
  g.confirm("paralysis", 4)
  eq(N().paralysis, 7, "and a late answer to an earlier click doesn't undo it")
  g.confirm("paralysis", 26)
  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.sent()
  g.confirm("paralysis", 7)

  -- stack entries, and the other curingset
  g.confirm("unweavingmind(2)", 6)
  g.sent()
  sk.serverprios_show("normal")
  check("a stack entry has arrows", click(g, "^^", up("unweavingmind(2)", 5)))
  sent = g.sent()
  check("which send it as name and count", sets(sent, "unweavingmind2", 5), sent)
  -- one svof made, with no number of its own yet but the one just sent
  g.confirm("unweavingmind(2)", 5)
  sk.serverprios_stackignore("unweavingmind", 3)
  g.sent()
  g.confirm("unweavingmind(3)", 26)
  sk.serverprios_stackignore("unweavingmind", 3)
  g.sent()
  eq(N()["unweavingmind(3)"], nil, "this test's premise: the player gave the third stack no number")
  sk.serverprios_vset("unweavingmind3", nil, 8)
  g.sent()
  sk.serverprios_show("normal")
  check("a stack entry waiting for its first number has arrows", click(g, "vv", up("unweavingmind(3)", 9)))
  sent = g.sent()
  check("that work", sets(sent, "unweavingmind3", 9), sent)
  sk.serverprios_show("slowcuring")
  check("the slowcuring list has its own arrows", click(g, "vv", 'serverprios_arrow("slowcuring", "asthma", 5)'))
  sent = g.sent()
  check("which send to the slowcuring set", sent:find("curingset switch slowcuring\ncuring priority asthma 5", 1, true) ~= nil, sent)
  eq(select(2, sent:gsub("asthma", "")), 1, "alone")
  text = printed(g, function() sk.serverprios_arrow("slowcuring", "asthma", 6) end)
  check("and show the slowcuring set again", text:find("priorities, slowcuring set:", 1, true) ~= nil, text)
  check("with its number just sent", text:find("\n   6: [^\n]*asthma %(sent%)") ~= nil, text)
  check("and the link to the whole of it", g.linked('... svo.sk.serverprios_show("slowcuring")'))
  g.sent()

  -- one svof keeps at 26: the arrows move the player's number
  local own = N().impaled
  text = printed(g, function() sk.serverprios_show("normal") end)
  check("something svof cures is at 26", text:find("\n  26: .*impaled %(svof cures it, yours " .. own .. "%)") ~= nil)
  text = printed(g, function() sk.serverprios_arrow("normal", "impaled", own + 1) end)
  check("and the list shows where the server has it", text:find("\n  26: .*impaled %(svof cures it, yours " .. own + 1 .. "%)") ~= nil, text)
  eq(N().impaled, own + 1, "its arrows move the player's number")
  eq(any_affliction(g.sent()), nil, "and send nothing")

  -- 25 to 26 is a click, so it warns as an edit in game does
  g.confirm("asthma", 25)
  g.sent()
  sk.serverprios_show("normal", "asthma")
  g.w.echoes = {}
  click(g, "vv", up("asthma", 26))
  g.sent()
  check("nothing is said before the game takes it", not g.echoed("so nothing cures it"))
  g.confirm("asthma", 26)
  check("a click to 26 on what the server cures warns that nothing cures it",
    g.echoed("asthma is at 26 in the normal set, so nothing cures it"))
  for _, name in ipairs({ "unweavingmind", "unweavingmind(2)" }) do
    sk.serverprios_arrow("normal", name, 26)
    g.sent()
    g.w.echoes = {}
    g.confirm(name, 26)
  end
  check("so does a click on a stack entry", g.echoed("so nothing cures it"))
  sk.serverprios_arrow("slowcuring", "paralysis", 26)
  g.sent()
  g.w.echoes = {}
  g.line("You will now cure using the slowcuring set.")
  g.confirm("paralysis", 26)
  check("and one in the slowcuring set", g.echoed("in the slowcuring set, so nothing cures it"))
  g.line("You will now cure using the normal set.")

  -- an arrow in an old list
  g.w.links = {}
  sk.serverprios_show("normal")
  N().prone = nil
  g.w.echoes = {}
  click(g, "vv", '"normal", "prone"')
  check("an arrow for an entry that is gone says so", g.echoed("Svof has no number for prone in the normal set any more"))
  svo.conf.serverprios = "auto"
  g.w.links, g.w.echoes = {}, {}
  sk.serverprios_arrow("normal", "asthma", 5)
  check("and one clicked after the switch to auto does nothing", g.echoed("in auto mode, Svof works out the server's numbers"))
  eq(any_affliction(g.sent()), nil, "sending nothing")
  sk.serverprios_show("normal")
  check("auto's list has no arrows", not g.linked("serverprios_arrow"))
end

-- clicks on what pva swaps
do
  local g = new_custom()
  local sk = g.sk
  sk.serverprios_toggle("pva")
  g.sent()
  g.w.echoes = {}
  sk.serverprios_arrow("normal", "paralysis", 26)
  check("a click to 26 on something swapped warns that nothing cures it", g.echoed("so nothing cures it"))
end

-- a click to the number the swap has just sent, before the game answers: the
-- other one swapped takes the new number. Each in turn, as either can be
-- confirmed first
for _, order in ipairs({ { "paralysis", "asthma" }, { "asthma", "paralysis" } }) do
  local g = new_custom()
  local sk = g.sk
  local function N() return g.svo.serverprios.normal end
  local name, other = order[1], order[2]
  local to = N()[other]
  check("this test's premise: pva swaps two numbers", to ~= N()[name])
  -- the game's numbers, as it is told them
  local game = {}
  local function answer(first)
    local sent, took = g.sent(), {}
    for _, entry in ipairs(order) do
      for number in sent:gmatch("%f[%w]" .. entry .. " (%d+)") do took[entry] = tonumber(number) end
    end
    for _, entry in ipairs({ first, first == name and other or name }) do
      if took[entry] then game[entry] = took[entry] g.confirm(entry, took[entry]) end
    end
    return next(took) ~= nil
  end
  sk.serverprios_toggle("pva")
  sk.serverprios_arrow("normal", name, to)
  answer(other)
  for _ = 1, 5 do if not answer(name) then break end end
  eq(N()[name], to, name .. " is the player's number")
  eq(game[name], to, "the game has what the swap gives " .. name)
  eq(game[other], to, "and " .. other .. " its new number")
end

-- the defence list, as the player pasted it from the game (2026-12-24)
local DEFLIST = [[
insomnia       : 7
cloak          : 6
dragonbreath   : 25
kola           : 1
fangbarrier    : 17
temperance     : 2
poisonresist   : 4
speed          : 3
levitating     : 5
insulation     : 25
antiforce      : 25
alertness      : 25
belltattoo     : 25
hypersight     : 25
durability     : 25
skywatch       : 25
precision      : 25
mindseye       : 16
deathsight     : 25
nightsight     : 17
dragonarmour   : 12
deafness       : 25
blindness      : 25
airpocket      : 25]]

do
  local g = new_game()
  local svo, sk = g.svo, g.sk
  for _, action in ipairs({ "insomnia", "cloak", "kola", "frost", "speed", "mindseye" }) do
    check("this test's premise: svof has a defence " .. action, svo.dict[action] ~= nil)
    svo.defkeepup.basic[action], svo.serverignore[action] = true, true
  end
  g.sent()
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.line("Your defence priorities for curing set normal:")
  g.lines(DEFLIST)
  g.line("", true)
  g.sent()
  function g.linked(code)
    for _, l in ipairs(g.w.links) do if l:find(code, 1, true) then return true end end
    return false
  end
  local function M() return svo.serverprios.defences.basic end
  local expected = sk.serverdefs_expected("normal")
  eq(expected.speed, 3, "the pasted list's numbers are what svof expects")
  eq(expected.temperance, 2, "by the game's names")
  -- a number that happens to be Svof's own place for it isn't the player's,
  -- and the places can differ from run to run, so these two are set
  M().speed, M().temperance = 3, 2
  sk.serverdefs_sendall()
  g.sent()

  local text = printed(g, function() sk.serverdefs_show() end)
  local order, last, sorted = {}, 0, true
  for name, number in text:gmatch("([%w_]+)%s+: (%d+)") do
    order[name] = tonumber(number)
    if order[name] < last then sorted = false end
    last = order[name]
  end
  check("the defence list has a line for each defence, as the game's does",
    order.cloak == 6 and order.insomnia == 7 and order.mindseye == 16 and order.speed == 3 and order.temperance == 2, text)
  check("in the order of their numbers", sorted, text)
  check("none is on it that keepup doesn't have", order.dragonarmour == nil and order.fangbarrier == nil, text)
  check("nothing goes above 1", order.kola == 1 and not g.linked('serverdefs_arrow("kola", 0, "basic")'))

  g.w.echoes = {}
  check("speed has an arrow down", click(g, "vv", 'svo.sk.serverdefs_arrow("speed", 4, "basic")'))
  text = table.concat(g.w.echoes)
  eq(M().speed, 4, "a click sets the mode's number")
  local sent = g.sent()
  check("and sends it at once, to both curingsets", select(2, sent:gsub("priority defence speed 4", "")) == 2, sent)
  check("and shows the list again", text:find("speed%s+: 4") ~= nil and g.linked("... svo.sk.serverdefs_show()"), text)
  check("the game's name reaches the defence svof has under another", click(g, "vv", 'serverdefs_arrow("temperance", 3, "basic")'))
  sent = g.sent()
  check("temperance is frost's", sets(sent, "temperance", 3), sent)

  -- arrows in a list printed in another defence mode, whatever its name is
  local modes = svo.serverprios.defences
  sk.serverdefs_show()
  svo.defs.mode, modes.combat = "combat", { speed = 20 }
  g.w.echoes = {}
  check("an old list's arrow is still there", click(g, "vv", 'serverdefs_arrow("speed", 5, "basic")'))
  eq(modes.combat.speed, 20, "it doesn't change the mode in use now")
  eq(modes.basic.speed, 4, "or the one it was printed in")
  check("and says why", g.echoed("that list was for basic mode, and you're in combat mode"))
  check("with a list to use instead", g.echoed("Your serverside defence numbers in combat mode"))
  g.sent()
  svo.defs.mode, modes['50% "odd"'] = '50% "odd"', { speed = 20 }
  svo.defkeepup['50% "odd"'], svo.defdefup['50% "odd"'] = { speed = true }, {}
  g.w.links = {}
  sk.serverdefs_show()
  check("a mode's name can have anything in it", click(g, "vv", 'serverdefs_arrow("speed", 21'))
  eq(modes['50% "odd"'].speed, 21, "and its arrows work")
  svo.defs.mode, modes['50% "odd"'], modes.combat = "basic", nil, nil
  svo.defkeepup['50% "odd"'], svo.defdefup['50% "odd"'] = nil, nil
  g.sent()
  printed(g, function() sk.serverdefs_arrow("nosuchdefence", 4, "basic") end)
  check("an arrow for a defence svof no longer has names it", g.echoed("nosuchdefence isn't a defence Svof knows"))

  M().speed = 25
  g.w.links = {}
  sk.serverdefs_show()
  check("nothing goes below 25", g.linked('serverdefs_arrow("speed", 24, "basic")') and not g.linked('serverdefs_arrow("speed", 26, "basic")'))
  -- a list longer than what a click shows of it
  for _, action in ipairs({ "dragonbreath", "sileris", "venom", "levitation", "caloric", "deathsight", "nightsight",
    "deaf", "blind" }) do
    svo.defkeepup.basic[action], svo.serverignore[action] = true, true
  end
  for name in pairs(sk.serverdefs_expected("normal")) do M()[name] = 20 end
  local function rows(around)
    local names = {}
    for name in printed(g, function() sk.serverdefs_show(around) end):gmatch("([%w_]+)%s+: %d+") do names[#names + 1] = name end
    return names
  end
  local all = rows()
  check("this test's premise: more defences than a click shows", #all > 14, #all)
  local inorder = {}
  for i, name in ipairs(all) do inorder[i] = name end
  table.sort(inorder)
  eq(table.concat(all, " "), table.concat(inorder, " "), "defences on one number are in alphabetical order")
  eq(table.concat(rows(all[8]), " "), table.concat(all, " ", 2, 14), "a click shows six either side of the one clicked")
  check("and not what the whole list says under it", not g.echoed("To change one, click its arrows"))
  M().speed = nil
  text = printed(g, function() sk.serverdefs_show() end)
  check("a defence with no number of the player's says it has Svof's order", text:find("speed%s+: %d+ %(Svof's order%)") ~= nil, text)

  svo.conf.serverprios = "auto"
  g.w.links = {}
  text = printed(g, function() sk.serverdefs_show() end)
  check("auto's defence list has no arrows", not g.linked("serverdefs_arrow"))
  check("or marks", not text:find("(Svof's order)", 1, true), text)
  text = printed(g, function() sk.serverdefs_arrow("speed", 5, "basic") end)
  check("an arrow clicked after the switch to auto is refused", text:find("in auto mode, Svof works out", 1, true) ~= nil, text)
  check("without the list again", not text:find("speed", 1, true), text)
end

-- vshow's entry, and the note over svof's own lists
do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local text = printed(g, svo.ashow)
  check("vshow in custom mode manages the server's priorities", text:find("Manage serverside priorities: ", 1, true) ~= nil)
  check("and calls the lists by balance Svof's own", text:find("Svof's own priorities (", 1, true) ~= nil
    and not text:find("View priorities", 1, true))
  check("keeping them and parry", g.linked("herb tempTimer") and g.linked("parry tempTimer"))
  for _, link in ipairs({ { "afflictions", "affliction priorities, normal set:", list = g.model.list("normal") },
    { "aeon/retardation", "affliction priorities, slowcuring set:", "serverprios_open", list = g.model.list("slowcuring") },
    { "defences", "Your serverside defence numbers in basic mode",
      list = "Your defence priorities for curing set normal:\nspeed : 3" } }) do
    g.w.echoes = {}
    check("vshow has a link for " .. link[1], click(g, link[1], link[3] or "svo.sk.server"))
    g.w.advance(0)
    check("which waits for the game's", not g.echoed(link[2]))
    g.lines(link.list)
    g.line("", true)
    check("and opens that list", g.echoed(link[2]))
  end

  -- svof's intlen uses math.log10, as above
  local math_ = g.w.env.math
  if not math_.log10 then
    g.w.env.math = setmetatable({ log10 = function(x) return math.log(x, 10) end }, { __index = math_ })
  end
  printed(g, function() svo.printorder("herb") end)
  check("vp herb says it is Svof's own list", g.echoed("This is Svof's own list"))
  check("and that defences without a number still go by it",
    g.echoed("goes by the order here only for defences you gave no number"))
  check("with a link to the server's", g.linked('your serverside priorities svo.sk.serverprios_open("normal")'))
  printed(g, function() svo.printordersync() end)
  check("and so does vp slowcuring", g.echoed("This is Svof's own list")
    and g.linked('your serverside priorities svo.sk.serverprios_open("slowcuring")'))

  printed(g, function() svo.printorder("herb", 5) svo.printordersync(5) end)
  check("a few lines of either don't repeat it", not g.echoed("This is Svof's own list"))

  svo.conf.serverprios = "auto"
  text = printed(g, svo.ashow)
  check("in auto mode vshow is as it was", text:find("View priorities (", 1, true) ~= nil
    and not text:find("serverside priorities", 1, true) and not g.linked("serverprios_open"))
  printed(g, function() svo.printorder("herb") end)
  check("and vp herb too", not g.echoed("This is Svof's own list"))
end

-- ===== opening a list reads it from the game first =====

do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  g.sent()

  -- nothing differs
  local text = printed(g, function() sk.serverprios_open("normal") end)
  eq(g.sent(true), "\ncuring priority list\n", "opening the list in use asks for it alone")
  check("and says so, drawing nothing yet", text:find("Reading the list from the game", 1, true) ~= nil
    and not text:find("normal set:", 1, true), text)
  sk.serverprios_open("normal")
  eq(g.sent(true), "\n\n", "opening it again while waiting asks nothing more")
  local hidden = 0
  g.w.env.deleteLine = function() hidden = hidden + 1 end
  g.line("Your affliction curing priorities for the priority set normal:")
  eq(hidden, 1, "the header of the game's list is hidden")
  hidden = 0
  text = printed(g, function() g.lines((g.model.list("normal"):gsub("^[^\n]*\n", "", 1))) end)
  local _, listlines = g.model.list("normal"):gsub("[^\n]+", "")
  -- the footer goes with the prompt after it (svo.deleteLineP)
  check("and so are its lines", hidden >= listlines - 2, hidden .. " of " .. listlines)
  check("with a link to read it again", g.linked('Refresh from game echo("\\n") svo.sk.serverprios_open("normal")'))
  check("the list is drawn once it is read", text:find("Your serverside affliction priorities, normal set:", 1, true) ~= nil)
  check("once", select(2, text:gsub("normal set:", "")) == 1)
  eq(text:sub(1, 1), "\n", "on a line of its own, as hiding the game's leaves the cursor on the one before")
  check("with nothing differing", not text:find("aren't the ones Svof has", 1, true) and not text:find("Svof has", 1, true), text)
  eq(g.sent(), "\n\n", "and nothing is sent")
  g.w.echoes = {}
  g.w.advance(20)
  check("no late message follows", not g.echoed("hasn't answered"))

  -- the other curingset
  sk.serverprios_open("slowcuring")
  eq(g.sent(true), "\ncuringset switch slowcuring\ncuring priority list\ncuringset switch normal\n",
    "the slowcuring list is switched to and back from")
  g.line(SWITCH_SLOW)
  text = printed(g, function() g.lines(g.model.list("slowcuring")) end)
  g.line(SWITCH_NORMAL)
  check("and drawn", text:find("slowcuring set:", 1, true) ~= nil)
  svo.sys.sync = true
  sk.serverprios_open("normal")
  eq(g.sent(true), "\ncuringset switch normal\ncuring priority list\ncuringset switch slowcuring\n",
    "in slow curing the normal one is")
  g.line(SWITCH_NORMAL)
  g.lines(g.model.list("normal"))
  g.line(SWITCH_SLOW)
  svo.sys.sync = false
  g.line("You will now cure using the mine set.")
  sk.serverprios_open("normal")
  eq(g.sent(true), "\ncuringset switch normal\ncuring priority list\ncuringset switch mine\n",
    "a curingset of the player's own is given back")
  g.line(SWITCH_NORMAL)
  g.lines(g.model.list("normal"))

  -- the game differs
  local had = N().paralysis
  g.model.sets.normal.paralysis = 9
  g.model.sets.normal.newaff = 7
  local lost = g.model.sets.normal.asthma
  g.model.sets.normal.asthma = nil
  sk.serverprios_open("normal")
  g.sent(true)
  text = printed(g, function() g.lines(g.model.list("normal")) end)
  check("the game's number is the one drawn", text:find("paralysis (Svof has " .. had .. ")", 1, true) ~= nil, text)
  check("one svof lacks is marked", text:find("newaff (not in Svof)", 1, true) ~= nil)
  check("and one the game lacks", text:find("asthma (not in the game", 1, true) ~= nil)
  check("in a yellow warning", text:find("<255,255,0>Warning: your serverside priorities", 1, true) ~= nil
    and text:find("<255,255,0>  normal set: paralysis", 1, true) ~= nil, text)
  check("and each is told", text:find("normal set: paralysis is 9 in the game and " .. had .. " in Svof", 1, true) ~= nil)
  eq(N().paralysis, had, "the table doesn't change until one is chosen")
  eq(g.sent(), "\n\n", "and nothing is sent until then")

  -- keep svof's
  local slow = svo.serverprios.slowcuring.paralysis
  sk.serverprios_sent.slowcuring.paralysis = 20
  check("Svof's can be kept", click(g, "Svof's", 'serverprios_keepsvof("normal")'))
  -- opened again before the game answers
  sk.serverprios_open("normal")
  text = printed(g, function() g.lines(g.model.list("normal")) end)
  check("until the game has it, that is no difference", not text:find("Warning", 1, true), text)
  check("but is marked", text:find("paralysis (sending)", 1, true) ~= nil, text)
  check("and named", text:find("Svof is still sending the game ", 1, true) ~= nil
    and text:find("paralysis (" .. had .. ")", 1, true) ~= nil, text)
  local listed = g.model.sets.normal
  g.model.sets.normal = {}
  for entry, number in pairs(listed) do g.model.sets.normal[entry] = number end
  g.model.sets.normal.paralysis, g.model.sets.normal.asthma = had, lost
  sk.serverprios_open("normal")
  text = printed(g, function() g.lines(g.model.list("normal")) end)
  check("one the list has already isn't", not text:find("still sending", 1, true)
    and not text:find("(sending)", 1, true), text)
  g.model.sets.normal = listed
  local sent = g.sent()
  check("which sends it", sets(sent, "paralysis", had) and sets(sent, "asthma", lost), sent)
  check("in that curingset only", not sent:find("switch slowcuring", 1, true), sent)
  eq(N().newaff, 7, "and takes what only the game had")

  -- keep the game's, for one curingset, without the other's list
  g.model.apply(sent)
  g.model.sets.normal.paralysis = 9
  g.lines("You have set the 'paralysis' affliction to the " .. had .. " priority.\nYou have set the 'asthma' affliction to the "
    .. lost .. " priority.")
  sk.serverread.sets.slowcuring = nil
  sk.serverprios_open("normal")
  g.sent(true)
  g.lines(g.model.list("normal"))
  check("the game's can be kept", click(g, "the game's", 'serverprios_keepgame("normal")'))
  eq(N().paralysis, 9, "which takes it")
  eq(svo.serverprios.slowcuring.paralysis, slow, "in that curingset only")
  check("and sends no paralysis", not g.sent():find(" paralysis ", 1, true))
end

do
  -- a send on its way isn't a difference, and an arrow asks for nothing
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  local had = N().paralysis
  g.sent()
  sk.serverprios_arrow("normal", "paralysis", had + 1)
  check("an arrow doesn't ask for the list", not g.sent(true):find("priority list", 1, true))
  g.model.sets.normal.stupidity = 20
  -- the game can have taken it with its line not read yet
  g.model.sets.normal.paralysis = had + 1
  sk.serverprios_open("normal")
  local text = printed(g, function() g.lines(g.model.list("normal")) end)
  check("one svof is waiting on isn't told", not text:find("paralysis is", 1, true), text)
  check("nor marked", not text:find("paralysis (Svof has", 1, true), text)
  check("and stays marked sent", text:find("paralysis (sent)", 1, true) ~= nil, text)
  check("which isn't still being sent", not text:find("still sending", 1, true), text)
  check("while a real difference is told", text:find("stupidity is 20", 1, true) ~= nil)
  click(g, "the game's", "serverprios_keepgame")
  eq(N().paralysis .. " " .. N().stupidity, had .. " 20", "keeping the game's leaves it alone")
  g.confirm("paralysis", had + 1)
  eq(N().paralysis, had + 1, "and its confirmation still counts")

  -- a send the game never answered is a difference after a minute
  sk.serverprios_arrow("normal", "paralysis", had + 5)
  g.sent()
  g.w.advance(61)
  g.model.sets.normal.paralysis = had + 1
  sk.serverprios_open("normal")
  g.lines(g.model.list("normal"))
  check("a send never answered stops waiting", sk.serverprios_pending.normal.paralysis == nil)
  g.sent()
  sk.serverprios_arrow("normal", "paralysis", had + 5)
  check("so it can be sent again", sets(g.sent(), "paralysis", had + 5))
  g.confirm("paralysis", had + 5)

  -- svof's swaps aren't differences
  sk.serverprios_toggle("pva")
  check("this test's premise: the swap moves two numbers", N().paralysis ~= N().asthma)
  g.model.apply(g.sent())
  g.w.advance(61)
  sk.serverprios_open("normal")
  text = printed(g, function() g.lines(g.model.list("normal")) end)
  check("a swap the game has isn't told", not text:find("paralysis is", 1, true) and not text:find("asthma is", 1, true), text)
  check("and is marked as one", text:find("paralysis (swapped", 1, true) ~= nil)
end

do
  -- no answer, auto mode, and the login check first
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  g.sent()
  local before = svo.serverprios.normal.paralysis
  sk.serverprios_open("normal")
  g.w.echoes = {}
  g.w.advance(6)
  check("with no answer, svof's own is drawn", g.echoed("The game hasn't answered yet") and g.echoed("normal set:"))
  g.model.sets.normal.paralysis = 9
  g.lines(g.model.list("normal"))
  eq(svo.serverprios.normal.paralysis, before, "a late list is still svof's, and isn't taken")
  g.w.advance(20)
  sk.serverprios_open("normal")
  g.w.advance(6)
  g.w.advance(11)
  g.lines(g.model.list("normal"))
  eq(svo.serverprios.normal.paralysis, 9, "and long after, one the player asks for is taken")

  g.login()
  g.sent(true)
  sk.serverprios_open("normal")
  g.w.echoes = {}
  g.model.sets.slowcuring.paralysis = 11
  g.answer(g.model.list("slowcuring"), g.model.list("normal"))
  check("the login check gets its lists first", g.echoed("slowcuring set: paralysis is 11"))
  g.w.echoes = {}
  g.lines(g.model.list("normal"))
  check("and the opened list comes after", g.echoed("Your serverside affliction priorities, normal set:"))

  -- the wait stops with the answer, so it can't end a later one early
  g.sent()
  sk.serverprios_open("normal")
  g.lines(g.model.list("normal"))
  g.w.advance(3)
  sk.serverprios_open("normal")
  g.w.echoes = {}
  g.w.advance(3)
  check("an answered wait doesn't time out a later one", not g.echoed("hasn't answered"))
  g.lines(g.model.list("normal"))

  svo.conf.serverprios = "auto"
  g.sent()
  g.w.echoes = {}
  sk.serverprios_open("normal")
  sk.serverdefs_open()
  eq(g.sent(true), "\n\n", "auto mode asks nothing")
  check("and draws at once", g.echoed("works out from its own lists, normal set:")
    and g.echoed("serverside defence numbers Svof works out"))
end

do
  -- the defences
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  for _, action in ipairs({ "insomnia", "cloak", "kola", "speed", "mindseye" }) do
    svo.defkeepup.basic[action], svo.serverignore[action] = true, true
  end
  sk.serverdefs_sendall()
  g.sent()
  local expected = sk.serverdefs_expected("normal")
  local names, numbers = {}, {}
  for name, number in pairs(expected) do names[#names + 1] = name; numbers[name] = number end
  table.sort(names)
  local first, second, third = names[1], names[2], names[3]
  check("this test's premise: three defences are kept up", third ~= nil)
  local function answer()
    g.line("Your defence priorities for curing set normal:")
    for name, number in pairs(numbers) do g.line(name .. " : " .. number) end
    g.line("", true)
  end
  sk.serverdefs_pending.normal = {}
  g.sent()
  sk.serverdefs_open()
  eq(g.sent(true), "\ncuring priority defence list\n", "opening the defences asks for their list")
  local text = printed(g, answer)
  check("and draws it with nothing differing", text:find("Your serverside defence numbers in basic mode", 1, true) ~= nil
    and not text:find("aren't the ones", 1, true), text)
  check("with a link to read it again", g.linked('Refresh from game echo("\\n") svo.sk.serverdefs_open()'))

  numbers[first], numbers[second], numbers.newdef = 24, nil, 9
  sk.serverdefs_open()
  text = printed(g, answer)
  check("the game's number is drawn", text:find(first .. "%s+: 24 %(Svof has ") ~= nil, text)
  check("one it lacks is marked", text:find(second .. "%s+: %d+ %(not in the game%)") ~= nil, text)
  check("and one svof lacks", text:find("newdef%s+: 9 %(not in Svof%)") ~= nil, text)
  check("with no arrows", not g.linked('"newdef"'))
  check("and the difference is told", text:find(first .. " is 24 in the game", 1, true) ~= nil)
  eq(sk.serverdefs_number(first), nil, "nothing is taken until chosen")
  g.sent()

  sk.serverdefs_arrow(third, 22, "basic")
  check("an arrow asks for no list", not g.sent(true):find("defence list", 1, true))
  sk.serverdefs_open()
  text = printed(g, answer)
  check("a defence svof is waiting on isn't told", not text:find(third .. " is ", 1, true), text)
  g.line(("You have set the '%s' defence to the 22 priority."):format(third))
  svo.defs.mode = "combat"
  click(g, "the game's numbers", "serverdefs_keepgame")
  check("the link is for the mode it was drawn in", g.echoed("That was for basic mode")
    and not (svo.serverprios.defences.combat or {})[first])
  svo.defs.mode = "basic"
  -- one that wasn't told, changed in game since
  g.line(("You have set the '%s' defence to the 21 priority."):format(names[4]))
  click(g, "the game's numbers", "serverdefs_keepgame")
  eq(sk.serverdefs_number(first), 24, "keeping the game's takes its number")
  eq(sk.serverdefs_number(third), 22, "and not the old one of a click since")
  eq(sk.serverdefs_number(names[4]), 21, "nor of an edit in game since")
end

do
  -- a click the game hasn't answered yet, and one it never does
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  for _, action in ipairs({ "cloak", "speed" }) do
    svo.defkeepup.basic[action], svo.serverignore[action] = true, true
  end
  sk.serverdefs_sendall()
  g.sent()
  sk.serverdefs_pending.normal = {}
  local function answer(changed)
    g.line("Your defence priorities for curing set normal:")
    for name, number in pairs(sk.serverdefs_expected("normal")) do
      g.line(name .. " : " .. (changed[name] or number))
    end
    g.line("", true)
  end
  sk.serverdefs_open()
  answer({ cloak = 24 })
  sk.serverdefs_arrow("speed", 22, "basic")
  sk.serverdefs_arrow("cloak", 20, "basic")
  click(g, "the game's numbers", "serverdefs_keepgame")
  eq(sk.serverdefs_number("speed") .. " " .. sk.serverdefs_number("cloak"), "22 20",
    "keeping the game's leaves clicks still on their way alone")

  -- svof's own sync isn't the player's choice, and neither is the other
  -- curingset's list
  g.sent()
  sk.serverdefs_pending.normal = {}
  sk.serverdefs_open()
  answer({ cloak = 24 })
  sk.serverread.deftold.slowcuring = {}
  sk.priochangecache = { special = {} }
  sk.serverdefs_sendall()
  g.sent()
  g.line("You have set the 'cloak' defence to the 20 priority.")
  click(g, "the game's numbers", "serverdefs_keepgame")
  eq(sk.serverdefs_number("cloak"), 24, "a sync of svof's in between doesn't undo the link")
  check("which sends the game's number again", g.sent():find("defence[^\n]* cloak 24") ~= nil)
  sk.serverdefs_pending.normal = {}
  sk.serverdefs_vset("speed", 22)

  g.sent()
  sk.serverdefs_pending.normal = {}
  sk.priochangecache = { special = {} }
  sk.serverdefs_sendall()
  g.sent()
  sk.serverdefs_open()
  local text = printed(g, function() answer({ speed = 5 }) end)
  check("a defence on its way is marked", text:find("speed%s+: 22 %(sending%)") ~= nil, text)
  check("and named, alone", text:find("Svof is still sending the game speed (22). ", 1, true) ~= nil, text)
  g.w.advance(61)
  sk.serverdefs_open()
  text = printed(g, function() answer({ speed = 5 }) end)
  check("in a yellow warning", text:find("<255,255,0>Warning: your serverside defences", 1, true) ~= nil
    and text:find("<255,255,0>  speed is", 1, true) ~= nil, text)
  check("and is a difference after a minute", text:find("speed is 5 in the game and 22 in Svof", 1, true) ~= nil, text)
  g.sent()
  click(g, "Svof's", "serverdefs_keepsvof")
  check("which Svof's sends again", g.sent():find("defence[^\n]* speed 22") ~= nil)

  -- a link from before a list that differs on nothing
  local old = g.w.links
  sk.serverdefs_pending.normal = {}
  sk.serverdefs_open()
  answer({})
  g.w.links = old
  g.sent()
  click(g, "the game's numbers", "serverdefs_keepgame")
  eq(sk.serverdefs_number("speed"), 22, "an old list's link doesn't undo what a newer one settled")

  -- only a defence svof doesn't know differs
  sk.serverdefs_pending.normal = {}
  sk.serverdefs_open()
  text = printed(g, function()
    g.line("Your defence priorities for curing set normal:")
    for name, number in pairs(sk.serverdefs_expected("normal")) do g.line(name .. " : " .. number) end
    g.line("newdef : 9")
    g.line("", true)
  end)
  check("an unknown defence is marked, with no choice to make", text:find("newdef%s+: 9 %(not in Svof%)") ~= nil
    and not g.linked("serverdefs_keepgame"), text)

  -- a line in the middle
  sk.serverdefs_open()
  text = printed(g, function()
    g.line("Your defence priorities for curing set normal:")
    g.line("speed : 5")
    g.line("Someone waves.")
  end)
  check("a defence list cut short isn't compared", text:find("cut the game's list short", 1, true) ~= nil
    and not text:find("in the game", 1, true), text)
  g.sent()
  sk.serverdefs_open()
  check("and can be asked for again at once", g.sent(true):find("defence list", 1, true) ~= nil)
  g.line("Your defence priorities for curing set normal:")
  g.line("speed : 5")
  text = printed(g, function() g.line(SWITCH_NORMAL) end)
  check("a switch ends one that is whole", text:find("speed is 5 in the game", 1, true) ~= nil, text)
  sk.serverdefs_open()
  g.line("Your defence priorities for curing set normal:")
  g.line("speed : 5")
  text = printed(g, function() g.line("Your affliction curing priorities for the priority set normal:") end)
  check("and so does the next list", text:find("speed is 5 in the game", 1, true) ~= nil, text)
end

do
  -- keeping the game's, for what its list lacks
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  N().blindness, N().deafness = 5, 6
  local asthma = N().asthma
  local function list(changed)
    local entries = {}
    for entry, number in pairs(g.model.sets.normal) do entries[entry] = changed[entry] or number end
    entries.blindness, entries.deafness = nil, nil
    if changed.asthma == false then entries.asthma = nil end
    local kept = g.model.sets.normal
    g.model.sets.normal = entries
    g.lines(g.model.list("normal"))
    g.model.sets.normal = kept
  end
  sk.serverprios_pending.normal = {}
  sk.serverprios_open("normal")
  list({ stupidity = 20, asthma = false })
  click(g, "Svof's", "serverprios_keepsvof")
  sk.serverprios_open("normal")
  list({ stupidity = 20, asthma = false, paralysis = 9 })
  -- unanswered for a minute, it still wasn't told
  g.w.advance(61)
  sk.serverprios_arrow("normal", "dizziness", 3)
  click(g, "the game's", "serverprios_keepgame")
  eq(N().asthma, asthma, "an entry on its way that the list lacks keeps its number")
  eq(N().paralysis, 9, "while what was told is taken")
  eq(tostring(N().blindness) .. " " .. tostring(N().deafness), "5 6", "and what the list can lack keeps its own")
  sk.serverread.sets.slowcuring = sk.serverread.sets.slowcuring or g.model.sets.slowcuring
  sk.serverprios_keepgame()
  eq(tostring(N().blindness) .. " " .. tostring(N().deafness), "5 6", "after the login check too")

  -- a click since the list was told
  g.sent()
  sk.serverprios_pending.normal = {}
  local had = N().paralysis
  sk.serverprios_open("normal")
  list({ paralysis = 14 })
  sk.serverprios_arrow("normal", "paralysis", had + 1)
  click(g, "the game's", "serverprios_keepgame")
  eq(N().paralysis, had, "keeping the game's leaves a click on its way alone")
  g.confirm("paralysis", had + 1)
  eq(N().paralysis, had + 1, "which then counts")

  -- both lists open before choosing
  sk.serverprios_pending = { normal = {}, slowcuring = {} }
  sk.serverprios_open("normal")
  list({ paralysis = 14 })
  local link = 'serverprios_keepgame("normal")'
  local links = g.w.links
  sk.serverprios_open("slowcuring")
  g.lines(g.model.list("slowcuring"))
  g.w.links = links
  click(g, "the game's", link)
  eq(N().paralysis, 14, "opening the other list doesn't undo the first one's link")
  g.sent()

  -- a line, or a prompt, in the middle
  for _, prompt in ipairs({ false, true }) do
    g.w.advance(61)
    g.sent()
    sk.serverprios_open("normal")
    local text = printed(g, function()
      g.line("Your affliction curing priorities for the priority set normal:")
      if prompt then g.line("", true) else g.line("Someone waves.") end
    end)
    check("a list cut short is told and drawn from svof's", text:find("cut the game's list short", 1, true) ~= nil
      and text:find("affliction priorities, normal set:", 1, true) ~= nil, text)
    g.sent()
    sk.serverprios_open("normal")
    check("and can be asked for again at once", g.sent(true):find("priority list", 1, true) ~= nil)
    g.lines(g.model.list("normal"))
  end

  -- the game refuses the switch, and lists the set it is on
  had = N().paralysis
  g.model.sets.normal.paralysis = 12
  sk.serverprios_open("slowcuring")
  local text = printed(g, function() g.lines(g.model.list("normal")) end)
  eq(N().paralysis, had, "another set's list isn't taken as the player's")
  check("and is told", text:find("The game listed its normal set, not its slowcuring set", 1, true) ~= nil, text)
  check("and the wait is over", next(sk.serverread.opening) == nil)

  -- a curingset of the player's own is given back by a second open too
  g.line("You will now cure using the mine set.")
  sk.serverprios_open("slowcuring")
  g.line(SWITCH_SLOW)
  g.sent(true)
  sk.serverprios_open("normal")
  check("a second list on its way still gives the set back",
    g.sent(true):find("switch normal\ncuring priority list\ncuringset switch mine\n", 1, true) ~= nil)
  g.w.advance(6)
  g.w.advance(11)

  g.line(SWITCH_NORMAL)
  sk.serverprios_open("slowcuring")
  check("until the player leaves it", g.sent(true):find("curing priority list\ncuringset switch normal\n", 1, true) ~= nil)
  g.line(SWITCH_SLOW)
  g.lines(g.model.list("slowcuring"))
  g.line(SWITCH_NORMAL)

  -- in slow curing svof's own commands don't pause curing
  g.line(SWITCH_SLOW)
  svo.sys.sync = true
  local working
  local sendAll = g.w.env.sendAll
  g.w.env.sendAll = function(...) working = sk.gnomes_are_working; return sendAll(...) end
  sk.serverprios_open("normal")
  g.w.env.sendAll = sendAll
  check("in slow curing the commands are svof's", working == true and not sk.gnomes_are_working)
  svo.sys.sync = false
end

-- ===== review fixes: narrow saves, pending defences, vimportprio server =====

-- counts the full saves and the narrow one
local function save_counters(g)
  local c = { full = 0, narrow = 0 }
  g.svo.signals.saveconfig:connect(function() c.full = c.full + 1 end, "count full saves")
  g.svo.serverprios_save = function() c.narrow = c.narrow + 1 end
  return c
end

do
  local g = new_custom()
  check("svo.serverprios_save exists", type(g.svo.serverprios_save) == "function")
  local c = save_counters(g)
  g.sk.serverprios_toggle("pva")
  g.sk.serverprios_toggle("pva")
  eq(c.full, 0, "pva saves without signals.saveconfig")
  eq(c.narrow, 2, "and saves the serverside priorities alone, once each time")
  g.sent()

  -- the player's edit in game
  g.line("You have set the 'paralysis' affliction to the 5 priority.")
  eq(g.svo.serverprios.normal.paralysis, 5, "an edit in game goes into the table")
  eq(c.narrow, 3, "and is saved with the narrow save")
  eq(c.full, 0, "not with signals.saveconfig")
  g.sent()

  -- the player's edits from svof: a click, one of a number svof holds
  -- elsewhere, and a defence's
  g.sk.serverprios_arrow("normal", "paralysis", 6)
  g.sent()
  eq(c.narrow, 3, "a click saves nothing before the game takes it")
  g.confirm("paralysis", 6)
  eq(c.narrow, 4, "then once, with the narrow save")
  g.sk.serverprios_arrow("normal", "impaled", 7)
  eq(c.narrow, 5, "so does one that only moves the player's number")
  g.svo.defkeepup.basic.cloak, g.svo.serverignore.cloak = true, true
  g.sk.serverdefs_arrow("cloak", 9, "basic")
  eq(c.narrow, 6, "and one in the defence list")
  eq(c.full, 0, "none of them with signals.saveconfig")
end

do
  local g = new_game()
  g.svo.defkeepup.basic.cloak, g.svo.defkeepup.combat.cloak = true, true
  g.svo.serverignore.cloak = true
  g.sent()
  g.sk.serverdefs_sendall()
  local sent = g.sent()
  check("auto: the sync sends defence numbers", sent:find("curing priority defence cloak", 1, true) ~= nil, sent)
  local pending = 0
  for _, set in pairs(g.sk.serverdefs_pending) do
    for _ in pairs(set) do pending = pending + 1 end
  end
  eq(pending, 0, "auto: nothing waits for a confirmation the game's list reader never gives")
end

do
  local g = new_custom()
  g.sent()
  g.sk.serverdefs_sendall()
  g.sk.serverdefs_sending("sleep", 7, false)
  local pending = 0
  for _, set in pairs(g.sk.serverdefs_pending) do
    for _ in pairs(set) do pending = pending + 1 end
  end
  check("custom: a defence send still waits for its confirmation", pending > 0)
end

do
  local g = new_custom()
  local dialogs = 0
  g.w.env.invokeFileDialog = function() dialogs = dialogs + 1 return "" end
  alias(g, "vimportprio", "", " server")
  eq(dialogs, 1, "vimportprio server asks for the file, as the plain import does with no name")
  check("and cancels on none", g.echoed("Cancelled; don't have anything to import."))
  alias(g, "vimportprio", "mine", " server")
  eq(dialogs, 1, "vimportprio <name> server asks for nothing")
  check("and looks for that name", g.echoed("svo/serverprios/mine"))
  check("the alias regex keeps `server` as a name only when it isn't alone",
    readfile(ALIASES .. "aliases.json"):find("(?!server$)", 1, true) ~= nil)
end

-- ===== defences =====

-- A defence's auto place is its rank in svof's sorted list for a balance, and
-- where priorities tie, pairs decides which entry survives and so the rank,
-- which Lua 5.2 and later randomise for each run. This gives the action's
-- entry on a balance a fixed rank, 1 or 2, in each curingset's list, so the
-- places a test assumes don't depend on that order. Rank 1 is a priority
-- above every other, which no tie can touch. Rank 2 is one just under the
-- first entry by name on that balance, put above every other, so that entry
-- is first and the action's is second. Every value it gives is above all
-- that exist, so two calls never share one. places is
-- { normal = rank, slowcuring = rank }
local function pinplaces(svo, action, balance, places)
  local fields = { aspriority = "normal", spriority = "slowcuring" }
  local top = { aspriority = 0, spriority = 0 }
  for _, entry in pairs(svo.dict) do
    for _, data in pairs(type(entry) == "table" and entry or {}) do
      if type(data) == "table" then
        for field in pairs(top) do
          if type(data[field]) == "number" then top[field] = math.max(top[field], data[field]) end
        end
      end
    end
  end
  local names = {}
  for name, entry in pairs(svo.dict) do
    local data = type(entry) == "table" and entry[balance]
    if name ~= action and type(data) == "table" and type(data.aspriority) == "number"
      and type(data.spriority) == "number" then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  local ahead = svo.dict[names[1]][balance]
  for field, set in pairs(fields) do
    svo.dict[action][balance][field] = top[field] + 1
    if places[set] == 2 then ahead[field] = top[field] + 2 end
  end
end

do
  local g = new_game()
  local svo, sk = g.svo, g.sk
  -- cloak on keepup, kept up by the server
  svo.defkeepup.basic.cloak, svo.defkeepup.combat.cloak = true, true
  svo.serverignore.cloak = true
  -- with auto's place for it fixed, first, so it is none of the player's
  -- numbers below
  pinplaces(svo, "cloak", "physical", { normal = 1, slowcuring = 1 })
  -- another defence, off keepup
  local other
  local names = {}
  for action, entry in pairs(svo.dict) do
    for _, data in pairs(type(entry) == "table" and entry or {}) do
      if type(data) == "table" and data.def and not data.undeffable and action ~= "cloak" and not entry.gamename then
        names[#names + 1] = action
        break
      end
    end
  end
  table.sort(names)
  other = names[1]
  check("this test's premise: a defence off keepup", other ~= nil and not svo.defkeepup.basic[other])
  local function deflist(entries)
    g.line("Your defence priorities for curing set normal:")
    for name, number in pairs(entries) do g.line(("%-18s: %d"):format(name, number)) end
    g.line("", true)
  end
  local function M() return svo.serverprios.defences and svo.serverprios.defences[svo.defs.mode] or {} end

  g.sent()
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  deflist({ cloak = 3 })
  eq(M().cloak, 3, "the switch takes the game's defence numbers into the mode in use")
  check("and says so", g.echoed("Took your serverside defence numbers for basic mode from the game: 1 defences"))

  local sent = g.sent()
  check("the switch sends a defence the player's number",
    sent:find("curingset switch slowcuring\ncuring priority defence[^\n]* cloak 3[ \n]") ~= nil, sent)
  check("to the curingset that wasn't read alone", select(2, sent:gsub(" cloak 3", "")) == 1, sent)
  g.line(SWITCH_SLOW)
  g.line("You have set the 'cloak' defence to the 3 priority.")
  g.line(SWITCH_NORMAL)
  eq(M().cloak, 3, "and its confirmation is svof's own")
  sk.serverdefs_sendall()
  eq(g.sent():find("defence cloak", 1, true), nil, "with nothing sent again")

  -- an edit in game
  g.line("You have set the 'cloak' defence to the 7 priority.")
  eq(M().cloak, 7, "an edit in game is the player's number in the mode in use")
  check("svof says so", g.echoed("cloak is 7 in basic mode."))
  sent = g.sent()
  check("and the other curingset gets the same number",
    sent:find("curingset switch slowcuring\ncuring priority defence cloak 7", 1, true) ~= nil, sent)
  check("but not the one that has it", select(2, sent:gsub("defence cloak 7", "")) == 1, sent)

  -- vset from svof
  sk.serverprios_vset("cloak", nil, "6")
  eq(M().cloak, 6, "vset <defence> <number> server sets the mode's number, as for an affliction")
  check("and names the mode", g.echoed("cloak is 6 in basic mode."))
  sent = g.sent()
  check("and sends it", sent:find("defence cloak 6", 1, true) ~= nil, sent)
  sk.serverprios_vset("cloak", "defences", "4")
  eq(M().cloak, 4, "vset <defence> defences <number> server does too")
  sk.serverprios_vset("cloak", "defence", "5")
  eq(M().cloak, 5, "and so does defence, singular")
  sent = g.sent()
  check("and sends it", sent:find("curing priority defence[^\n]* cloak 5", 1) ~= nil, sent)

  -- a name that is an affliction too sets the affliction, and says how to set the defence
  sk.serverprios_vset("blindness", nil, "4")
  sent = g.sent()
  check("blindness, a defence and an affliction, sets the affliction",
    sent:find("curing priority blind 4", 1, true) ~= nil and not sent:find("defence blind", 1, true), sent)
  check("and says how to set the defence", g.echoed("blindness is a defence too. To set the defence's number, use vset blindness defence 4 server."))
  g.w.echoes = {}
  sk.serverprios_vset("blindness", "affliction", "6")
  sent = g.sent()
  check("affliction before the number sets the affliction", sent:find("curing priority blind 6", 1, true) ~= nil, sent)
  check("without the note", not g.echoed("is a defence too"))
  sk.serverprios_vset("blindness", "afflictions", "7")
  sent = g.sent()
  check("and so does afflictions", sent:find("curing priority blind 7", 1, true) ~= nil, sent)

  -- a defence named like an affliction only the game's list has goes to the
  -- affliction: svof's names for afflictions don't cover those
  svo.dict.icebound = { gamename = nil, misc = { def = true } }
  check("this test's premise: icebound is on the game's list and has no svof name",
    svo.serverprios.normal.icebound ~= nil and sk.serverprionames().icebound == nil)
  sk.serverprios_vset("icebound", nil, "3")
  sent = g.sent()
  check("a name on the game's list is an affliction, whatever else svof calls it",
    sent:find("curing priority icebound 3", 1, true) ~= nil and not sent:find("defence icebound", 1, true), sent)
  svo.dict.icebound = nil
  sk.serverprios_vset("blind", nil, "4")
  sent = g.sent()
  check("blind, the defence's own name, sets the defence", sent:find("defence blind 4", 1, true) ~= nil
    or g.echoed("blind is 4 in basic mode"), sent)
  sk.serverprios_vset("cloak", "defences", "30")
  check("a number past 25 is refused", g.echoed("use a number from 1 to 25"))
  sk.serverprios_vset("notadefence", "defences", "3")
  check("and a name that isn't a defence", g.echoed("notadefence isn't a defence Svof knows"))

  -- an edit of a defence off keepup
  g.line(("You have set the '%s' defence to the 4 priority."):format(other))
  eq(M()[other], 4, "an edit of a defence off keepup is kept")
  sent = g.sent()
  check("but keepup decides: svof takes it back off", sent:find("defence " .. other .. " reset", 1, true) ~= nil, sent)
  check("and says how to keep it up", g.echoed("isn't on your keepup there, so Svof took it back off"))

  -- taken off in game
  g.line("You have set the 'cloak' defence to the 0 priority.")
  sent = g.sent()
  check("a defence on keepup taken off in game goes back on", sent:find("defence cloak 5", 1, true) ~= nil, sent)
  check("and svof says why", g.echoed("cloak is on your keepup in basic mode, so Svof put it back"))
  eq(M().cloak, 5, "keeping the player's number")

  -- another defence mode
  svo.defs.mode = "combat"
  svo.signals["svo switched defence mode"]:emit("combat")
  sent = g.sent()
  local auto = sk.serverdefs_expected().cloak
  check("a mode with no numbers of its own has Svof's order", auto ~= 5 and sent:find("defence cloak " .. auto, 1, true) ~= nil, sent)
  svo.defs.mode = "basic"
  svo.signals["svo switched defence mode"]:emit("basic")
  sent = g.sent()
  check("and switching back sends the player's number", sent:find("defence cloak 5", 1, true) ~= nil, sent)

  -- the mode commands
  svo.copy_defmode("basic", "copied")
  eq(svo.serverprios.defences.copied and svo.serverprios.defences.copied.cloak, 5, "vcopy defmode copies the numbers")
  svo.rename_defmode("copied", "renamed")
  eq(svo.serverprios.defences.renamed and svo.serverprios.defences.renamed.cloak, 5, "vrename defmode moves them")
  eq(svo.serverprios.defences.copied, nil, "from the old name")
  svo.delete_defmode("renamed")
  eq(svo.serverprios.defences.renamed, nil, "vdelete defmode drops them")

  -- vp serverdefs
  g.w.echoes = {}
  sk.serverdefs_show()
  check("vp serverdefs shows the mode's numbers", g.echoed("Your serverside defence numbers in basic mode"))
  local listed = false
  for _, e in ipairs(g.w.echoes) do if e:find("^cloak%s+: 5$") then listed = true end end
  check("with each defence at its number", listed)
  check("and the ones off keepup", g.echoed("Off your keepup, so not on the server's list: " .. other .. " (4)"))

  -- the check at login
  svo.logging_in = true
  svo.signals.changecuring:emit()
  svo.logging_in = false
  svo.signals.changecuring:emit()
  sent = g.sent(true)
  check("login asks for the defence list too", sent:find("curing priority defence list", 1, true) ~= nil, sent)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.w.echoes = {}
  deflist({ cloak = 9 })
  check("a defence number changed elsewhere is shown", g.echoed("cloak is 9 in the game and 5 in Svof."))
  sk.serverdefs_keepgame("normal")
  eq(M().cloak, 9, "keeping the game's takes its number")

  -- export and import carry every mode's numbers
  local loaded = assert(sk.serverprios_importtext(sk.serverprios_exporttext("mine")))
  eq(loaded.defences.basic.cloak, 9, "an export holds the defence numbers")
  loaded.defences.nosuchmode = { cloak = 2 }
  local skipped = sk.serverprios_takeexport(loaded)
  eq(table.concat(skipped, " "), "nosuchmode", "an import leaves out a mode the player doesn't have")
  eq(svo.serverprios.defences.nosuchmode, nil, "without making it")
end

do
  -- auto mode keeps svof's numbers
  local g = new_game()
  g.svo.defkeepup.basic.cloak, g.svo.serverignore.cloak = true, true
  g.sent()
  g.line("You have set the 'cloak' defence to the 7 priority.")
  eq(g.svo.serverprios.defences, nil, "auto: an edit in game isn't kept")
  g.sk.serverprios_vset("cloak", "defences", "5")
  check("and vset defences server is refused", g.echoed("in auto mode, Svof works out the server's numbers"))
end

-- ===== the game never lists =====

do
  local g = new_game()
  g.mode("custom")
  g.settle()
  eq(g.sk.serverread.asked, nil, "svof stops waiting for a list that never comes")
  check("and says so", g.echoed("The game didn't list your serverside priorities"))
  eq(g.count("normal"), 0, "with no numbers taken")
end

-- ===== round-one review fixes =====

local function defmode(g)
  return g.svo.serverprios.defences and g.svo.serverprios.defences[g.svo.defs.mode] or {}
end

do
  -- a curingset other than normal and slowcuring, such as the game's DEFAULT
  local g = new_custom()
  local svo = g.svo
  svo.defkeepup.basic.cloak, svo.serverignore.cloak = true, true
  pinplaces(svo, "cloak", "physical", { normal = 1, slowcuring = 1 })
  g.sk.serverprios_ask("switch")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.line("Your defence priorities for curing set normal:")
  g.line("cloak             : 3")
  g.line("", true)
  eq(defmode(g).cloak, 3, "this test's premise: cloak is 3 in the mode in use")
  g.sent()

  local ok, err = pcall(function()
    g.line("You will now cure using the default set.")
    g.lines((LIST_PLAIN:gsub("priority set normal", "priority set default", 1):gsub("2:  paralysis, ", "2:  ", 1)
      :gsub("26: blindness", "26: paralysis, blindness", 1)))
  end)
  check("a list of a curingset svof doesn't manage reads without an error", ok, err)
  eq(svo.serverprios.default, nil, "and isn't taken as a set of svof's")
  eq(svo.serverprios.normal.paralysis, 2, "nor into the normal set")
  ok, err = pcall(g.line, "You have set the 'paralysis' affliction to the 9 priority.")
  check("an affliction confirmed in that set reads without an error", ok, err)
  eq(svo.serverprios.normal.paralysis, 2, "and isn't the player's number in svof's sets")
  ok, err = pcall(g.line, "You have set the 'cloak' defence to the 7 priority.")
  check("a defence confirmed in that set reads without an error", ok, err)
  eq(defmode(g).cloak, 3, "and isn't the player's number for the mode")
  ok, err = pcall(function()
    g.line("Your defence priorities for curing set default:")
    g.line("cloak             : 9")
    g.line("", true)
  end)
  check("a defence list of that set reads without an error", ok, err)
  eq(defmode(g).cloak, 3, "and isn't taken into the mode's numbers")
  local sent = g.sent()
  eq(any_affliction(sent), nil, "none of it sends an affliction number")
  eq(sent:find("defence cloak", 1, true), nil, "nor a defence number")
end

do
  -- the game refuses a priority command past its spam limit, and svof sends
  -- the recent ones again: each is confirmed twice
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  sk.serverprios_toggle("pva")
  local sent = g.sent(true)
  check("this test's premise: pva's batch went out", sets(sent, "paralysis", 4) and sets(sent, "asthma", 2), sent)
  svo.hitpriospamlimit()
  sent = g.sent()
  check("a refusal sends the batch again", select(2, sent:gsub(" paralysis 4", "")) == 2, sent)
  for _ = 1, 2 do
    g.confirm("paralysis", 4)
    g.confirm("asthma", 2)
  end
  eq(N().paralysis .. " " .. N().asthma, "2 4", "the batch confirmed twice isn't the player's")
  eq(any_affliction(g.sent()), nil, "and isn't answered")
end

do
  -- a resent stack entry svof made, which follows its plain entry
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  vignore(g, "unweavingmind", 2)
  g.sent()
  g.confirm("unweavingmind(2)", 26)
  vignore(g, "unweavingmind", 2)
  local sent = g.sent(true)
  check("this test's premise: the stack entry svof made gets the plain entry's 25", sets(sent, "unweavingmind2", 25), sent)
  svo.hitpriospamlimit()
  g.sent()
  local list = sk.serverprios_pending.normal["unweavingmind(2)"]
  eq(list and #list, 2, "the resent stack entry waits again under the name the game lists")
  for _ = 1, 2 do g.confirm("unweavingmind(2)", 25) end
  eq(svo.serverprios.normal["unweavingmind(2)"], nil, "and both confirmations are svof's")
end

do
  -- a resent affliction the game takes under another name
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.serverprios.normal.blindness = 5
  sk.serverprios_send()
  local sent = g.sent(true)
  check("this test's premise: blindness goes out as blind", sets(sent, "blind", 5), sent)
  svo.hitpriospamlimit()
  g.sent()
  local p = sk.serverprios_pending.normal
  eq(p.blindness and #p.blindness, 2, "blind, resent, waits again under blindness, the name the game confirms")
  eq(p.blind, nil, "and not under blind")
end

do
  -- a resent defence
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local sent
  svo.defkeepup.basic.cloak, svo.serverignore.cloak = true, true
  sk.serverdefs_sendall()
  sent = g.sent(true)
  local number = tonumber(sent:match("defence[^\n]* cloak (%d+)"))
  check("this test's premise: cloak's number went out", number ~= nil, sent)
  svo.hitpriospamlimit()
  g.sent()
  g.w.echoes = {}
  for _ = 1, 2 do g.line(("You have set the 'cloak' defence to the %d priority."):format(number or 0)) end
  check("a resent defence confirmed twice is svof's both times", not g.echoed("cloak is "))
  eq(sk.serverdefs_pending.normal.cloak, nil, "and nothing is left waiting")
end

do
  -- the spam-limit resend works without the hook
  local g = new_custom()
  g.sk.onprioresend = nil
  g.sk.serverprios_toggle("pva")
  g.sent(true)
  local ok, err = pcall(g.svo.hitpriospamlimit)
  check("without Serverside's hook, the resend still works", ok, err)
  check("and sends the batch again", sets(g.sent(), "paralysis", 4))
end

do
  -- a defence list svof asked for that never comes
  local g = new_game()
  g.sent()
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.settle()
  eq(g.sk.serverread.defasked, nil, "svof stops waiting for a defence list that never comes")
  g.line("Your defence priorities for curing set normal:")
  eq(g.sk.serverread.deflist and g.sk.serverread.deflist.asked, nil, "so the player's own list later is the player's")
  g.line("", true)
end

do
  -- defences on two balances are sent once, so they wait for one confirmation
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local two = {}
  for _, action in ipairs({ "deathsight", "insomnia", "thirdeye" }) do
    local n = 0
    for _, data in pairs(svo.dict[action] or {}) do
      if type(data) == "table" and data.def then n = n + 1 end
    end
    if n == 2 then two[#two + 1] = action end
  end
  eq(#two, 3, "this test's premise: deathsight, insomnia and thirdeye are defences on two balances")
  svo.defkeepup.basic.thirdeye, svo.serverignore.thirdeye = true, true
  -- with the player's number, both balances send the same
  svo.serverprios.defences = { basic = { thirdeye = 7 } }
  g.sent()
  sk.serverdefs_sendall()
  local sent = g.sent(true)
  eq(select(2, sent:gsub(" thirdeye 7", "")), 2, "this test's premise: thirdeye goes out once to each curingset")
  local list = sk.serverdefs_pending.normal.thirdeye
  eq(list and #list, 1, "and waits for one confirmation")
end

do
  -- a class change reruns the loader
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  sk.serverprios_vset("paralysis", nil, "3")
  g.sent()
  svo.loader.serverside()
  eq(sk.serverprios_edits.normal.paralysis, 3, "a class change keeps the edits waiting for the game")
  check("and what svof sent", sk.serverprios_pending.normal.paralysis ~= nil)
  g.confirm("paralysis", 3)
  eq(svo.serverprios.normal.paralysis, 3, "so the edit goes into the table once the game takes it")
end

-- ===== the checks behind the pending sends and the edits =====

do
  -- the same entry and number twice in one tick go out once
  local g = new_custom()
  local svo = g.svo
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  local sent = g.sent()
  check("this test's premise: 26 and 2 go out once each", sent:find(" paralysis 26 paralysis 2\n", 1, true) ~= nil, sent)
  g.confirm("paralysis", 26)
  g.confirm("paralysis", 2)
  check("both confirmed, the game gets 26 back for the ignore", sets(g.sent(), "paralysis", 26))
end

do
  -- a send whose confirmation was lost stops waiting at the next one confirmed
  local g = new_custom()
  local svo = g.svo
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.sent()
  svo.unsetignore("paralysis")
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.sent()
  g.confirm("paralysis", 2)
  g.confirm("paralysis", 26)
  eq(svo.serverprios.normal.paralysis, 26, "a 26 after svof's later 2 was confirmed is the player's")
end

do
  -- a stack entry svof made, given the player's own number from elsewhere
  local g = new_custom()
  vignore(g, "unweavingmind", 2)
  g.model.apply(g.sent())
  vignore(g, "unweavingmind", 2)
  g.model.apply(g.sent())
  g.model.sets.normal["unweavingmind(2)"] = 7
  g.lines(g.model.list("normal"))
  eq(g.svo.serverprios.normal["unweavingmind(2)"], 7, "a number of the player's on a stack entry svof made is taken")
end

do
  -- a reset in game asks for no defence list
  local g = new_custom()
  g.line(RESET)
  eq(g.sk.serverread.defasked, nil, "a reset doesn't wait for a defence list")
end

do
  -- autoslick moves only plain entries out of 1
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.autoslick = true
  g.confirm("unweavingmind(2)", 1)
  g.sent()
  svo.affl.slickness, svo.affl.asthma, svo.affl.anorexia = {}, {}, {}
  sk.serverprios_autoslick()
  local sent = g.sent()
  check("this test's premise: autoslick puts asthma first", sets(sent, "asthma", 1), sent)
  check("and leaves a stack entry at 1 where it is", not sent:find(" unweavingmind2 ", 1, true), sent)
end

do
  -- auto mode's numbers stop at 25
  local g = new_custom()
  local most = 0
  for _, number in pairs(g.sk.autoserverprios("normal")) do most = math.max(most, number) end
  eq(most, 25, "auto mode's numbers go up to 25 and no further")
end

do
  -- stack 1 is the plain entry
  local g = new_custom()
  g.sk.serverprios_vset("unweavingmind1", nil, "3")
  local sent = g.sent()
  check("vset of stack 1 sets the plain entry", sets(sent, "unweavingmind", 3) and not sent:find("unweavingmind1", 1, true), sent)
end

do
  -- vset of the number the game already has, while svof keeps another
  local g = new_custom()
  local svo = g.svo
  svo.setignore("paralysis", true)
  svo.signals["svo ignore changed"]:emit("paralysis")
  g.sent()
  g.confirm("paralysis", 26)
  g.sent()
  g.sk.serverprios_vset("paralysis", nil, "26")
  eq(svo.serverprios.normal.paralysis, 26, "a number the game already has goes into the table at once")
end

-- ===== round-two review fixes =====

-- the game answering what svof sent, in the order sent: each curingset
-- switch, and each affliction and defence a priority command sets
local function play(g, sent)
  local listnames = { blind = "blindness", deaf = "deafness" }
  for cmd in sent:gmatch("[^\n]+") do
    local set = cmd:match("^curingset switch (%w+)$")
    if set then g.line("You will now cure using the " .. set .. " set.") end
    local defences = cmd:match("^curing priority defence (.+)$")
    local afflictions = not defences and cmd:match("^curing priority (.+)$")
    if defences and defences ~= "list" and defences ~= "list reset" then
      for name, value in defences:gmatch("(%S+) (%S+)") do
        local number = value == "reset" and 0 or tonumber(value)
        if number then
          g.line(("You have set the '%s' defence to the %d priority."):format(listnames[name] or name, number))
        end
      end
    elseif afflictions and afflictions ~= "list" and not afflictions:lower():find("^reset") then
      for name, number in afflictions:gmatch("(%S+) (%d+)") do
        local plain, stack = name:match("^(.-)(%d+)$")
        local entry = (plain and plain ~= "") and (plain .. "(" .. stack .. ")") or listnames[name] or name
        g.confirm(entry, tonumber(number))
      end
    end
  end
end

-- the game refuses past its spam limit while a later send hasn't gone out:
-- in this tick's queue, or waiting its turn under the limit. The resend goes
-- out ahead of it, so it is confirmed ahead of it
for _, where in ipairs({ "queue", "pending" }) do
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  sk.serverprios_toggle("pva")
  play(g, g.sent(true))
  g.w.advance(2.5)
  sk.serverprios_toggle("pva")
  play(g, g.sent(true))
  -- on again, before the refusal of the sends above comes
  local allowed = sk.prio_uses_allowed
  if where == "pending" then sk.prio_uses_allowed = 2 end
  sk.serverprios_toggle("pva")
  if where == "pending" then
    play(g, g.sent(true))
    check("this test's premise: pva's third send waits its turn under the limit", #sk.priopending > 0)
  else
    check("this test's premise: pva's third send waits in this tick's queue", #sk.affqueue > 0)
  end
  svo.hitpriospamlimit()
  sk.prio_uses_allowed = allowed
  for _ = 1, 4 do g.w.advance(3); play(g, g.sent(true)) end
  eq(N().paralysis .. " " .. N().asthma, "2 4",
    "a resend, confirmed ahead of a send still to go out (" .. where .. "), isn't the player's")
  sk.serverprios_toggle("pva")
  for _ = 1, 4 do g.w.advance(3); play(g, g.sent(true)) end
  eq(N().paralysis .. " " .. N().asthma, "2 4", "and pva off after it leaves the player's numbers (" .. where .. ")")
end

do
  -- the same for a defence: cloak has the player's 6 in basic mode and
  -- Svof's order in combat
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.defkeepup.basic.cloak, svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true, true
  svo.serverprios.defences = { basic = { cloak = 6 } }
  pinplaces(svo, "cloak", "physical", { normal = 1, slowcuring = 1 })
  local function mode(name)
    svo.defs.mode = name
    svo.signals["svo switched defence mode"]:emit(name)
  end
  mode("combat")
  local sent = g.sent(true)
  local auto = tonumber(sent:match("defence[^\n]* cloak (%d+)"))
  check("this test's premise: combat mode sends cloak Svof's order", auto ~= nil and auto ~= 6, sent)
  play(g, sent)
  g.w.advance(2.5)
  mode("basic")
  sent = g.sent(true)
  check("this test's premise: basic mode sends cloak the player's 6", sets(sent, "cloak", 6), sent)
  play(g, sent)
  g.w.echoes = {}
  mode("combat")
  local queued = false
  for _, prio in ipairs(sk.defqueue) do
    if prio == " cloak " .. tostring(auto) then queued = true end
  end
  check("this test's premise: combat's number waits in this tick's queue", queued)
  svo.hitpriospamlimit()
  for _ = 1, 4 do g.w.advance(3); play(g, g.sent(true)) end
  eq(svo.serverprios.defences.combat and svo.serverprios.defences.combat.cloak, nil,
    "a resent defence, confirmed ahead of a send still to go out, gives combat mode no number of the player's")
  check("and svof doesn't take a number as the player's", not g.echoed("cloak is "))
end

do
  -- a reset of a curingset that isn't svof's, such as the game's DEFAULT
  local g = new_custom()
  g.sent()
  g.w.echoes = {}
  g.line("You will now cure using the default set.")
  g.line(RESET)
  local sent = g.sent(true)
  check("a reset of a curingset svof doesn't manage asks for no list", not sent:find("curing priority list", 1, true), sent)
  check("and doesn't switch curingsets", not sent:find("curingset switch", 1, true), sent)
  check("nor says svof's priorities were reset", not g.echoed("Your serverside priorities were reset"))
end

do
  -- a vset whose command a class change dropped before it went out never
  -- reached the game, so a later send of that number is svof's
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  local function N() return svo.serverprios.normal end
  sk.serverprios_vset("paralysis", nil, "3")
  sk.resetserversideprios()
  sk.resyncserversideprios()
  local sent = g.sent()
  check("this test's premise: the vset never went out", not sets(sent, "paralysis", 3), sent)
  eq(sk.serverprios_edits.normal.paralysis, nil, "a class change drops an edit whose command it dropped")
  play(g, sent)
  eq(N().paralysis, 2, "this test's premise: the game kept the player's 2")
  -- the player sets asthma to 3 in game, and pva gives paralysis that number
  g.confirm("asthma", 3)
  sk.serverprios_toggle("pva")
  sent = g.sent()
  check("this test's premise: pva sends paralysis 3", sets(sent, "paralysis", 3), sent)
  play(g, sent)
  eq(N().paralysis, 2, "svof's own 3 isn't taken for the dropped vset of 3")
end

-- ===== round-three review fixes =====

-- the game's defence numbers in each curingset, from the commands it took in
-- the order sent, and the player's edits in game
local function new_defgame()
  local game = { normal = {}, slowcuring = {}, active = "normal" }
  function game.apply(sent)
    for cmd in sent:gmatch("[^\n]+") do
      local set = cmd:match("^curingset switch (%w+)$")
      if set then game.active = set end
      local defences = cmd:match("^curing priority defence (.+)$")
      if defences and defences ~= "list" and defences ~= "list reset" then
        for name, value in defences:gmatch("(%S+) (%S+)") do
          game[game.active][name] = value == "reset" and 0 or tonumber(value)
        end
      end
    end
  end
  -- the player sets a defence in game, in the curingset in use
  function game.edit(g, name, number)
    game[game.active][name] = number
    g.line(("You have set the '%s' defence to the %d priority."):format(name, number))
  end
  return game
end

-- cloak with the player's 6 in basic mode, sent by the switch to it
local function cloak6(g)
  local svo = g.svo
  svo.defkeepup.basic.cloak, svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true, true
  svo.serverprios.defences = { basic = { cloak = 6 } }
  svo.defs.mode = "basic"
  svo.signals["svo switched defence mode"]:emit("basic")
  local sent = g.sent(true)
  check("this test's premise: the switch sends cloak the player's 6 in both curingsets",
    select(2, sent:gsub("defence cloak 6", "")) == 2, sent)
  return sent
end

-- lets everything svof sends go out and be confirmed, and returns it
local function playout(g, game)
  local all = ""
  for _ = 1, 4 do
    g.w.advance(3)
    local sent = g.sent(true)
    game.apply(sent)
    play(g, sent)
    all = all .. sent
  end
  return all
end

do
  -- the player's edit in game reaches the game ahead of svof's own send
  local g = new_custom()
  local game = new_defgame()
  local sent = cloak6(g)
  game.edit(g, "cloak", 9)
  eq(g.svo.serverprios.defences.basic.cloak, 9, "a defence edit crossing svof's send is the player's number")
  game.apply(sent)
  play(g, sent)
  playout(g, game)
  eq(game.normal.cloak, 9, "svof's crossed send landing after it gets the player's number back in the set in use")
  eq(game.slowcuring.cloak, 9, "and the other curingset has it too")
  eq(g.svo.serverprios.defences.basic.cloak, 9, "and svof keeps it")
end

do
  -- a spam-limit resend of svof's older send lands after the player's edit
  local g = new_custom()
  local game = new_defgame()
  local sent = cloak6(g)
  game.apply(sent)
  play(g, sent)
  g.w.advance(1)
  game.edit(g, "cloak", 9)
  g.svo.hitpriospamlimit()
  local resent = playout(g, game)
  check("this test's premise: the refusal resends cloak 6", resent:find("defence cloak 6", 1, true) ~= nil, resent)
  eq(game.normal.cloak, 9, "a resend landing after the player's defence edit gets the player's number back")
  eq(game.slowcuring.cloak, 9, "in both curingsets")
  eq(g.svo.serverprios.defences.basic.cloak, 9, "and svof keeps it")
end

do
  -- nothing crossed: svof's own confirmations send nothing more
  local g = new_custom()
  local game = new_defgame()
  local sent = cloak6(g)
  game.apply(sent)
  play(g, sent)
  local more = playout(g, game)
  eq(more:find("curing priority defence", 1, true), nil, "svof's own defence numbers, confirmed, aren't answered")
  eq(game.normal.cloak .. " " .. game.slowcuring.cloak, "6 6", "and the game keeps them")
end

do
  -- a defence on two balances with no number of the player's is sent its
  -- place on each, and the game keeps the last: that isn't sent again
  local g = new_custom()
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  svo.defkeepup.basic.thirdeye, svo.serverignore.thirdeye = true, true
  g.sent()
  sk.serverdefs_sendall()
  local sent = g.sent(true)
  check("this test's premise: thirdeye goes out", sent:find(" thirdeye ", 1, true) ~= nil, sent)
  game.apply(sent)
  play(g, sent)
  local more = playout(g, game)
  eq(more:find("curing priority defence", 1, true), nil, "a defence sent two places isn't sent again once confirmed")
end

do
  -- with no number of the player's, each curingset has the defence's place
  -- in its own list, and the two can differ
  local g = new_custom()
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  pinplaces(svo, "cloak", "physical", { normal = 2, slowcuring = 1 })
  svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true
  svo.defs.mode = "combat"
  svo.signals["svo switched defence mode"]:emit("combat")
  local sent = g.sent(true)
  local normal = tonumber(sent:match("^\ncuring priority defence[^\n]* cloak (%d+)"))
  local slow = tonumber(sent:match("curingset switch slowcuring\ncuring priority defence[^\n]* cloak (%d+)"))
  check("this test's premise: cloak has another place in each curingset",
    normal ~= nil and slow ~= nil and normal ~= slow, sent)
  game.apply(sent)
  play(g, sent)
  local more = playout(g, game)
  eq(more:find("curing priority defence", 1, true), nil, "each curingset's own number, confirmed, isn't sent again")
end

do
  -- a number of svof's own, the last on its way, confirmed after the defence
  -- went off the server's list. Waited on directly: a resend repeats the
  -- reset after it, so the game's own order doesn't leave it last
  local g = new_custom()
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  local sent = cloak6(g)
  game.apply(sent)
  play(g, sent)
  g.w.advance(1)
  svo.serverignore.cloak = false
  svo.signals["svo serverignore changed"]:emit("cloak")
  playout(g, game)
  check("this test's premise: svof keeping cloak up itself takes it off the game's list",
    game.normal.cloak == 0 and game.slowcuring.cloak == 0, game.normal.cloak .. " " .. game.slowcuring.cloak)
  sk.serverdefs_sending("cloak", 6, false)
  game.normal.cloak = 6
  g.w.echoes = {}
  g.line("You have set the 'cloak' defence to the 6 priority.")
  check("this test's premise: the 6 is svof's own, not the player's edit", not g.echoed("cloak is 6"))
  playout(g, game)
  eq(game.normal.cloak .. " " .. game.slowcuring.cloak, "0 0", "a defence off the list goes off again")
end

-- ===== round-four review fixes =====

-- walks svo.dict with the given actions first, whatever order pairs would
-- take, and returns what puts pairs back
local function dictfirst(g, first)
  local dict, real = g.svo.dict, g.w.env.pairs
  g.w.env.pairs = function(t)
    if t ~= dict then return real(t) end
    local keys, seen = {}, {}
    for _, k in ipairs(first) do
      if dict[k] ~= nil then keys[#keys + 1] = k; seen[k] = true end
    end
    for k in real(dict) do
      if not seen[k] then keys[#keys + 1] = k end
    end
    local i = 0
    return function()
      i = i + 1
      local k = keys[i]
      if k ~= nil then return k, dict[k] end
    end, t, nil
  end
  return function() g.w.env.pairs = real end
end

-- Sentinel's and Druid's frost is the game's temperance defence, and so is
-- the temperance morph, which the server can't keep up. A lookup that meets
-- the morph first must still find frost. A made-up undeffable one named
-- before frost, met first too, makes the name alone not enough
for _, class in ipairs({ "Sentinel", "Druid" }) do
  local g = new_custom(class)
  local game = new_defgame()
  local svo = g.svo
  check(class .. ": this test's premise: frost is the game's temperance, and so is the morph, undeffable",
    svo.dict.frost and svo.dict.frost.gamename == "temperance" and svo.dict.frost.purgative.def
      and svo.dict.temperance and svo.dict.temperance.physical.def and svo.dict.temperance.physical.undeffable)
  svo.dict.aatemperance = { gamename = "temperance", physical = { def = true, undeffable = true } }
  local restore = dictfirst(g, { "aatemperance", "temperance" })
  svo.defkeepup.basic.frost, svo.serverignore.frost = true, true
  svo.serverprios.defences = { basic = { temperance = 6 } }
  svo.defs.mode = "basic"
  svo.signals["svo switched defence mode"]:emit("basic")
  local sent = g.sent(true)
  check(class .. ": this test's premise: frost goes out as temperance 6 in both curingsets",
    select(2, sent:gsub("defence temperance 6", "")) == 2, sent)
  game.apply(sent)
  play(g, sent)
  local more = playout(g, game)
  eq(more:find("temperance reset", 1, true), nil, class .. ": frost's own number, confirmed, doesn't take it off")
  eq(game.normal.temperance .. " " .. game.slowcuring.temperance, "6 6", class .. ": and the game keeps it")

  g.w.echoes = {}
  game.edit(g, "temperance", 9)
  more = playout(g, game)
  eq(svo.serverprios.defences.basic.temperance, 9, class .. ": an edit of temperance in game is the player's number")
  check(class .. ": for frost", g.echoed("frost is 9 in basic mode."))
  eq(more:find("temperance reset", 1, true), nil, class .. ": and doesn't take it off the server's list")
  eq(game.normal.temperance .. " " .. game.slowcuring.temperance, "9 9", class .. ": both curingsets have it")
  restore()
  svo.dict.aatemperance = nil
end

do
  -- the player's own list, read while svof's send of a defence waits its turn
  local g = new_custom()
  local game = new_defgame()
  local sk = g.sk
  local sent = cloak6(g)
  game.apply(sent)
  play(g, sent)
  playout(g, game)
  sk.serverdefs_vset("cloak", 9)
  sent = g.sent(true)
  check("this test's premise: the 9 is on its way", sk.serverdefs_pending.normal.cloak ~= nil)
  -- the game lists what it has before the 9 lands
  g.line("Your defence priorities for curing set normal:")
  g.line("cloak             : 6")
  g.line("", true)
  eq(defmode(g).cloak, 9, "a list read while svof's send waits doesn't take the old number as the player's")
  game.apply(sent)
  play(g, sent)
  playout(g, game)
  eq(defmode(g).cloak .. " " .. game.normal.cloak .. " " .. game.slowcuring.cloak, "9 9 9",
    "and the table and the game agree once it lands")
end

-- a custom-mode svof in combat mode, where cloak has no number of the
-- player's and another place in each curingset, and a game that took all it
-- sent
local function cloakplaces()
  local g = new_custom()
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  pinplaces(svo, "cloak", "physical", { normal = 2, slowcuring = 1 })
  svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true
  -- everything goes out again, as after a reset
  sk.priochangecache = { special = {} }
  svo.defs.mode = "combat"
  svo.signals["svo switched defence mode"]:emit("combat")
  local sent = g.sent(true)
  game.apply(sent)
  play(g, sent)
  playout(g, game)
  check("this test's premise: cloak has another place in each curingset",
    game.normal.cloak and game.slowcuring.cloak and game.normal.cloak ~= game.slowcuring.cloak,
    tostring(game.normal.cloak) .. " " .. tostring(game.slowcuring.cloak))
  eq(defmode(g).cloak, nil, "this test's premise: cloak has no number of the player's in combat mode")
  -- the game's defence list of a curingset
  function g.deflist(set)
    g.line("Your defence priorities for curing set " .. set .. ":")
    local names = {}
    for name, number in pairs(game[set]) do
      if number ~= 0 then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do g.line(("%-18s: %d"):format(name, game[set][name])) end
    g.line("", true)
  end
  return g, game
end

do
  -- the defences in slow curing, whose places are its own
  local g, game = cloakplaces()
  local svo, sk = g.svo, g.sk
  svo.sys.sync = true
  g.sent()
  sk.serverdefs_pending = { normal = {}, slowcuring = {} }
  sk.serverdefs_open()
  check("in slow curing the slowcuring set's defences are asked for",
    g.sent(true):find("curingset switch normal", 1, true) == nil)
  local text = printed(g, function() g.deflist("slowcuring") end)
  check("and compared with its own places", text:find("cloak%s+: " .. game.slowcuring.cloak .. " ") ~= nil
    and not text:find("cloak is", 1, true), text)
  text = printed(g, function() sk.serverdefs_show("cloak") end)
  check("which a click's reprint draws too", text:find("cloak%s+: " .. game.slowcuring.cloak .. " ") ~= nil, text)
  svo.sys.sync = false

  -- no answer
  sk.serverdefs_open()
  g.w.echoes = {}
  g.w.advance(6)
  check("with no answer, svof's own defences are drawn", g.echoed("hasn't answered yet")
    and g.echoed("Your serverside defence numbers"))
  g.w.echoes = {}
  sk.serverdefs_open()
  check("and drawn again when opened again", g.echoed("Your serverside defence numbers"))
  g.w.advance(11)

  -- both curingsets' lists open before choosing
  local places = { normal = game.normal.cloak, slowcuring = game.slowcuring.cloak }
  sk.serverdefs_open()
  game.normal.cloak = 23
  g.deflist("normal")
  local links = g.w.links
  svo.sys.sync = true
  sk.serverdefs_open()
  game.slowcuring.cloak = 22
  text = printed(g, function() g.deflist("slowcuring") end)
  check("this test's premise: the other list differs too", text:find("cloak is 22", 1, true) ~= nil, text)
  svo.sys.sync = false
  g.w.links = links
  click(g, "the game's numbers", 'serverdefs_keepgame("normal"')
  eq(defmode(g).cloak, 23, "opening the other set's list doesn't undo the first one's link")
  defmode(g).cloak = nil
  game.normal.cloak, game.slowcuring.cloak = places.normal, places.slowcuring
  sk.serverdefs_sendall()
  g.sent()
  sk.serverdefs_pending = { normal = {}, slowcuring = {} }

  -- a stale link of another mode
  sk.serverdefs_open()
  local kept = game.normal.cloak
  game.normal.cloak = 24
  g.deflist("normal")
  game.normal.cloak = kept
  g.sent()
  svo.defs.mode = "basic"
  g.w.echoes = {}
  click(g, "Svof's", "serverdefs_keepsvof")
  check("Svof's is for the mode it was drawn in too", g.echoed("That was for combat mode"))
  eq(g.sent(), "\n\n", "and sends nothing")

  -- auto mode since the lists were asked for
  sk.serverdefs_open()
  sk.serverprios_open("normal")
  svo.conf.serverprios = "auto"
  g.w.echoes = {}
  sk.serverdefs_pending = { normal = {}, slowcuring = {} }
  svo.defs.mode = "combat"
  game.normal.cloak = 24
  g.deflist("normal")
  g.lines(g.model.list("normal"))
  check("switched to auto in between, both are auto's", g.echoed("defence numbers Svof works out")
    and g.echoed("priorities Svof works out") and not g.echoed("in the game") and not g.echoed("Svof has"))
end

do
  -- the check at login, in the slowcuring set
  local g, game = cloakplaces()
  g.svo.sys.sync = true
  g.w.echoes = {}
  g.login()
  local sent = g.sent(true)
  check("this test's premise: with sync on, login asks for the slowcuring set's defence list last",
    sent:find("curingset switch slowcuring\ncuring priority list\ncuring priority defence list", 1, true) ~= nil, sent)
  g.line(SWITCH_NORMAL)
  g.lines(g.model.list("normal"))
  g.line(SWITCH_SLOW)
  g.lines(g.model.list("slowcuring"))
  g.deflist("slowcuring")
  check("a slowcuring defence list with svof's own places shows no difference",
    not g.echoed("your serverside defences in the game aren't"))
  check("nor one for cloak", not g.echoed("cloak is"))
  g.svo.sys.sync = false
end

do
  -- the player's own list of the slowcuring set
  local g, game = cloakplaces()
  g.line(SWITCH_SLOW)
  g.deflist("slowcuring")
  eq(defmode(g).cloak, nil, "the slowcuring set's own place isn't taken as the player's number")
  g.sk.serverdefs_sendall()
  local more = playout(g, game)
  eq(more:find("defence[^\n]* cloak "), nil, "so the next sync sends nothing for it")
  eq(game.normal.cloak ~= game.slowcuring.cloak, true, "each curingset keeps its own place")
end

-- ===== round-five review fixes =====

-- a defence on two balances, with no number of the player's, in combat mode,
-- first on the first of its balances by name and second on the other in both
-- curingsets (pinplaces), so its two places differ whichever way pairs breaks
-- ties in svof's lists, and a game
-- that took all svof sent. Then, in each curingset, the place that isn't the
-- one serverdefs_expected keeps is sent alone, as an incremental sync of that
-- balance does, so the game keeps it: the order the sync walks balances in
-- doesn't decide it
local function twoplaces(def)
  local g = new_custom()
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  local balances = {}
  for balance, data in pairs(svo.dict[def]) do
    if type(data) == "table" and data.def then balances[#balances + 1] = balance end
  end
  table.sort(balances)
  check(def .. ": this test's premise: it is a defence on two balances", #balances == 2, #balances)
  pinplaces(svo, def, balances[1], { normal = 1, slowcuring = 1 })
  pinplaces(svo, def, balances[2], { normal = 2, slowcuring = 2 })
  svo.defkeepup.combat[def], svo.serverignore[def] = true, true
  sk.priochangecache = { special = {} }
  svo.defs.mode = "combat"
  svo.signals["svo switched defence mode"]:emit("combat")
  local sent = g.sent(true)
  game.apply(sent)
  play(g, sent)
  playout(g, game)

  local other = {}
  for _, set in ipairs({ "normal", "slowcuring" }) do
    local root = set == "slowcuring" and sk.priochangecache.slowcuring or sk.priochangecache
    local want = sk.serverdefs_expected(set)[def]
    for _, balance in ipairs(sk.syncbalances) do
      local cache = root and root[balance]
      if cache and cache[def] and cache[def] ~= want then other[set] = cache[def]; cache[def] = nil end
    end
  end
  sk.serverdefs_sendall()
  playout(g, game)
  for set, number in pairs(other) do
    eq(game[set][def], number, ("this test's premise: the game keeps %s's other place in the %s set"):format(def, set))
  end

  function g.deflist(set)
    g.line("Your defence priorities for curing set " .. set .. ":")
    for name, number in pairs(game[set]) do
      if number ~= 0 then g.line(("%-18s: %d"):format(name, number)) end
    end
    g.line("", true)
  end
  return g, game, other
end

for _, def in ipairs({ "insomnia", "deathsight", "thirdeye" }) do
  -- the check at login, and keeping svof's after it. Each curingset has a
  -- game of its own: keeping svof's in one resends the defence to both
  for _, set in ipairs({ "normal", "slowcuring" }) do
    local g, game, other = twoplaces(def)
    check(def .. ": this test's premise: its two places differ in the " .. set .. " set", other[set] ~= nil)
    eq(defmode(g)[def], nil, def .. ": this test's premise: it has no number of the player's")
    g.svo.sys.sync = set == "slowcuring"
    local first = set == "slowcuring" and "normal" or "slowcuring"
    g.w.echoes = {}
    g.login()
    g.sent(true)
    g.line("You will now cure using the " .. first .. " set.")
    g.lines(g.model.list(first))
    g.line("You will now cure using the " .. set .. " set.")
    g.lines(g.model.list(set))
    g.deflist(set)
    check(def .. ": the login check takes its other place in the " .. set .. " set as svof's",
      not g.echoed("your serverside defences in the game aren't"))
    g.sk.serverdefs_keepsvof(set, nil, true)
    local more = playout(g, game)
    eq(more:find(" " .. def .. " ", 1, true), nil, def .. ": and keeping svof's sends nothing for it (" .. set .. ")")
    g.svo.sys.sync = false
    eq(defmode(g)[def], nil, def .. ": and it gets no number of the player's (" .. set .. ")")
  end
end

for _, def in ipairs({ "insomnia", "deathsight", "thirdeye" }) do
  -- the player's own list showing the other place
  local g, _, other = twoplaces(def)
  for _, set in ipairs({ "normal", "slowcuring" }) do
    check(def .. ": this test's premise: its two places differ in the " .. set .. " set", other[set] ~= nil)
    g.line("You will now cure using the " .. set .. " set.")
    g.deflist(set)
    eq(defmode(g)[def], nil, def .. ": a list the player asks for with its other place in the " .. set
      .. " set takes no number of the player's")
  end
end

-- vset temperance <number> server for Sentinel and Druid is frost, which the
-- server keeps up, not the temperance morph it can't
for _, class in ipairs({ "Sentinel", "Druid" }) do
  local g = new_custom(class)
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  svo.defkeepup.basic.frost, svo.serverignore.frost = true, true
  svo.serverprios.defences = { basic = { temperance = 6 } }
  svo.defs.mode = "basic"
  svo.signals["svo switched defence mode"]:emit("basic")
  local sent = g.sent(true)
  game.apply(sent)
  play(g, sent)
  playout(g, game)

  g.w.echoes = {}
  sk.serverprios_vset("temperance", nil, "9")
  local more = playout(g, game)
  eq(svo.serverprios.defences.basic.temperance, 9, class .. ": vset temperance server sets frost's number")
  check(class .. ": and sends it to the normal set", more:find("^\ncuring priority defence[^\n]* temperance 9") ~= nil, more)
  check(class .. ": and to the slowcuring set",
    more:find("curingset switch slowcuring\ncuring priority defence[^\n]* temperance 9") ~= nil, more)
  check(class .. ": and says it for frost", g.echoed("frost is 9 in basic mode."))
  check(class .. ": not that it isn't on keepup", not g.echoed("isn't on your keepup"))
  eq(game.normal.temperance .. " " .. game.slowcuring.temperance, "9 9", class .. ": the game has it in both")

  g.w.echoes = {}
  sk.serverprios_vset("frost", nil, "11")
  playout(g, game)
  eq(svo.serverprios.defences.basic.temperance, 11, class .. ": vset frost server still sets it")
  eq(game.normal.temperance .. " " .. game.slowcuring.temperance, "11 11", class .. ": in both curingsets")
end

do
  -- custom starting with sync on reads only the slowcuring set's defence
  -- list, where cloak has another place than in the normal set
  local g = new_game()
  function g.confirm(name, number)
    g.line(("You have set the '%s' affliction to the %d priority."):format(name, number))
  end
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  pinplaces(svo, "cloak", "physical", { normal = 2, slowcuring = 1 })
  svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true
  svo.defs.mode = "combat"
  g.sent()
  sk.serverdefs_sendall()
  game.apply(g.sent())
  local normal, slow = game.normal.cloak, game.slowcuring.cloak
  check("this test's premise: auto mode gave cloak another place in each curingset",
    normal and slow and normal ~= slow, tostring(normal) .. " " .. tostring(slow))

  svo.sys.sync = true
  g.mode("custom")
  local sent = g.sent(true)
  check("this test's premise: the switch reads the slowcuring set's defence list",
    sent:find("curingset switch slowcuring\ncuring priority list\ncuring priority defence list", 1, true) ~= nil, sent)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.line(SWITCH_SLOW)
  g.line("Your defence priorities for curing set slowcuring:")
  g.line(("%-18s: %d"):format("cloak", slow))
  g.line("", true)
  check("this test's premise: that was the switch's read", g.echoed("Took your serverside defence numbers for combat mode"))
  eq(defmode(g).cloak, nil, "auto's place in the set read isn't taken as the player's number")
  sk.serverdefs_sendall()
  playout(g, game)
  eq(game.normal.cloak .. " " .. game.slowcuring.cloak, normal .. " " .. slow, "so each curingset keeps its own place")
  svo.sys.sync = false
end

do
  -- a number in the set read that isn't auto's is the player's, for both.
  -- Auto mode gave cloak its places, and the player then changed it in game
  -- in the normal set alone
  local g = new_game()
  function g.confirm(name, number)
    g.line(("You have set the '%s' affliction to the %d priority."):format(name, number))
  end
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true
  svo.defs.mode = "combat"
  g.sent()
  sk.serverdefs_sendall()
  game.apply(g.sent())
  check("this test's premise: auto mode gave cloak a place in each curingset",
    game.normal.cloak ~= nil and game.slowcuring.cloak ~= nil)
  local mine = 3
  while mine == game.normal.cloak or mine == game.slowcuring.cloak do mine = mine + 1 end
  game.normal.cloak = mine
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.line("Your defence priorities for curing set normal:")
  g.line(("%-18s: %d"):format("cloak", mine))
  g.line("", true)
  eq(defmode(g).cloak, mine, "the switch takes a number that isn't auto's as the player's")
  playout(g, game)
  eq(game.normal.cloak .. " " .. game.slowcuring.cloak, mine .. " " .. mine,
    "and the switch sends it to both curingsets")
end

-- ===== round-six review fixes =====

-- puts mindseye on keepup in combat mode, lets the game take it, and changes
-- it in game in one curingset to a number that is none of its places, so the
-- login check has a difference to show. Returns that number
local function mindseyeedit(g, game, set)
  local svo, sk = g.svo, g.sk
  check("this test's premise: mindseye is a defence", svo.dict.mindseye ~= nil)
  svo.defkeepup.combat.mindseye, svo.serverignore.mindseye = true, true
  sk.serverdefs_sendall()
  playout(g, game)
  local mine = 2
  while mine == game.normal.mindseye or mine == game.slowcuring.mindseye do mine = mine + 1 end
  game[set].mindseye = mine
  return mine
end

-- the check at login of the set in use, and the game's numbers kept after it
local function keepgame(g, set)
  local first = set == "slowcuring" and "normal" or "slowcuring"
  g.svo.sys.sync = set == "slowcuring"
  g.w.echoes = {}
  g.login()
  g.sent(true)
  g.line("You will now cure using the " .. first .. " set.")
  g.lines(g.model.list(first))
  g.line("You will now cure using the " .. set .. " set.")
  g.lines(g.model.list(set))
  g.deflist(set)
  g.sk.serverdefs_keepgame(set)
  g.svo.sys.sync = false
end

for _, set in ipairs({ "normal", "slowcuring" }) do
  -- cloak has auto's place in the set read, which the other curingset can't
  -- share, and mindseye the player's number
  local g, game = cloakplaces()
  local places = game.normal.cloak .. " " .. game.slowcuring.cloak
  local mine = mindseyeedit(g, game, set)
  keepgame(g, set)
  check("this test's premise: the login check shows mindseye (" .. set .. ")",
    g.echoed(("mindseye is %d in the game"):format(mine)))
  check("and not cloak (" .. set .. ")", not g.echoed("cloak is"))
  local more = playout(g, game)
  eq(defmode(g).mindseye, mine, "keeping the game's takes the number the player changed (" .. set .. ")")
  eq(game.normal.mindseye .. " " .. game.slowcuring.mindseye, mine .. " " .. mine,
    "and both curingsets get it (" .. set .. ")")
  eq(defmode(g).cloak, nil, "auto's place in the set read isn't the player's number (" .. set .. ")")
  eq(more:find("defence[^\n]* cloak "), nil, "so nothing is sent for it (" .. set .. ")")
  eq(game.normal.cloak .. " " .. game.slowcuring.cloak, places, "and each curingset keeps its own place (" .. set .. ")")
end

for _, def in ipairs({ "insomnia", "deathsight", "thirdeye" }) do
  -- a defence on two balances, with the place in the set read that isn't the
  -- one serverdefs_expected keeps
  for _, set in ipairs({ "normal", "slowcuring" }) do
    local g, game, other = twoplaces(def)
    check(def .. ": this test's premise: its two places differ in the " .. set .. " set", other[set] ~= nil)
    local before = game.normal[def] .. " " .. game.slowcuring[def]
    local mine = mindseyeedit(g, game, set)
    keepgame(g, set)
    check(def .. ": this test's premise: the login check shows mindseye (" .. set .. ")",
      g.echoed(("mindseye is %d in the game"):format(mine)))
    local more = playout(g, game)
    eq(defmode(g).mindseye, mine, def .. ": keeping the game's takes mindseye's (" .. set .. ")")
    eq(defmode(g)[def], nil, def .. ": but not its other place, which is svof's (" .. set .. ")")
    eq(more:find(" " .. def .. " ", 1, true), nil, def .. ": so nothing is sent for it (" .. set .. ")")
    eq(game.normal[def] .. " " .. game.slowcuring[def], before, def .. ": and the game keeps its places (" .. set .. ")")
  end
end

-- ===== round-seven review fixes =====

-- the numbers each curingset was sent for a defence: { normal = {...},
-- slowcuring = {...} }, as the words sent, in order. inuse is the curingset
-- in use when sent begins
local function defsent(sent, name, inuse)
  local to, active = { normal = {}, slowcuring = {} }, inuse
  for cmd in sent:gmatch("[^\n]+") do
    local set = cmd:match("^curingset switch (%w+)$")
    if set then active = set end
    local defences = cmd:match("^curing priority defence (.+)$")
    for sentname, value in (defences or ""):gmatch("(%S+) (%S+)") do
      if sentname == name then table.insert(to[active], value) end
    end
  end
  return to
end

for _, set in ipairs({ "normal", "slowcuring" }) do
  -- mindseye at its places, changed in game in one curingset with no line
  -- confirming it, and the player's own list of that curingset read
  local other = set == "slowcuring" and "normal" or "slowcuring"
  local g, game = cloakplaces()
  local mine = mindseyeedit(g, game, set)
  eq(defmode(g).mindseye, nil, "this test's premise: mindseye has no number of the player's (" .. set .. ")")
  g.svo.sys.sync = set == "slowcuring"
  game.active = set
  g.line("You will now cure using the " .. set .. " set.")
  g.deflist(set)
  eq(defmode(g).mindseye, mine, "a list the player asks for takes a number that isn't svof's (" .. set .. ")")
  local to = defsent(playout(g, game), "mindseye", set)
  eq(table.concat(to[other], " "), tostring(mine), "and sends it to the other curingset (" .. set .. ")")
  eq(table.concat(to[set], " "), "", "and nothing to the one read, which has it (" .. set .. ")")
  eq(game.normal.mindseye .. " " .. game.slowcuring.mindseye, mine .. " " .. mine,
    "so both curingsets have it (" .. set .. ")")
  g.svo.sys.sync = false
end

for _, set in ipairs({ "normal", "slowcuring" }) do
  -- the switch to custom reading a number that isn't auto's, which the
  -- player set in game in the curingset in use
  local other = set == "slowcuring" and "normal" or "slowcuring"
  local g = new_game()
  function g.confirm(name, number)
    g.line(("You have set the '%s' affliction to the %d priority."):format(name, number))
  end
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true
  svo.defs.mode = "combat"
  svo.sys.sync = set == "slowcuring"
  g.sent()
  sk.serverdefs_sendall()
  game.apply(g.sent())
  check("this test's premise: auto mode gave cloak a place in each curingset (" .. set .. ")",
    game.normal.cloak ~= nil and game.slowcuring.cloak ~= nil)
  local mine = 3
  while mine == game.normal.cloak or mine == game.slowcuring.cloak do mine = mine + 1 end
  game[set].cloak = mine
  g.mode("custom")
  g.sent(true)
  g.line("You will now cure using the " .. other .. " set.")
  g.lines(other == "slowcuring" and LIST_SLOW or LIST_PLAIN)
  g.line("You will now cure using the " .. set .. " set.")
  g.lines(set == "slowcuring" and LIST_SLOW or LIST_PLAIN)
  g.line("Your defence priorities for curing set " .. set .. ":")
  g.line(("%-18s: %d"):format("cloak", mine))
  g.line("", true)
  eq(defmode(g).cloak, mine, "this test's premise: the switch takes cloak's number as the player's (" .. set .. ")")
  local to = defsent(playout(g, game), "cloak", set)
  eq(table.concat(to[other], " "), tostring(mine), "the switch sends it to the other curingset (" .. set .. ")")
  eq(table.concat(to[set], " "), "", "and nothing to the one read, which has it (" .. set .. ")")
  eq(game.normal.cloak .. " " .. game.slowcuring.cloak, mine .. " " .. mine, "so both have it (" .. set .. ")")
  svo.sys.sync = false
end

for _, set in ipairs({ "normal", "slowcuring" }) do
  -- the game's numbers kept after the login check: the list was read at
  -- login, and the curingset read can have changed since, so svof's record
  -- of it stays as it was and both curingsets are sent what differs
  local other = set == "slowcuring" and "normal" or "slowcuring"
  local g, game = cloakplaces()
  local mine = mindseyeedit(g, game, set)
  keepgame(g, set)
  -- keepgame puts sync back off, and the game is on the normal set again
  g.line(SWITCH_NORMAL)
  local to = defsent(playout(g, game), "mindseye", "normal")
  eq(table.concat(to[other], " "), tostring(mine), "keeping the game's sends the other curingset its number (" .. set .. ")")
  eq(table.concat(to[set], " "), tostring(mine), "and the one read, which svof hasn't sent it (" .. set .. ")")
end

-- the switch, with the player's old number
do
  -- a number the player had for a defence before custom, with the game at
  -- auto's place for it in the curingset the switch reads: the defence has
  -- none of the player's from then on
  local g = new_game()
  function g.confirm(name, number)
    g.line(("You have set the '%s' affliction to the %d priority."):format(name, number))
  end
  local svo, sk = g.svo, g.sk
  svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true
  svo.defs.mode = "combat"
  g.sent()
  sk.serverdefs_sendall()
  local sent = g.sent()
  local auto = tonumber(sent:match("^\ncuring priority defence[^\n]* cloak (%d+)"))
  check("auto mode sent cloak its place in the normal set", auto ~= nil, sent)
  local mine = auto == 9 and 10 or 9
  svo.serverprios.defences = { combat = { cloak = mine } }
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  g.line("Your defence priorities for curing set normal:")
  g.line(("%-18s: %d"):format("cloak", auto))
  g.line("", true)
  check("that was the switch's read", g.echoed("Took your serverside defence numbers for combat mode"))
  eq(defmode(g).cloak, nil, "the switch reading auto's place drops the number the player had")
end

-- ===== round-eight review fixes =====

for _, set in ipairs({ "normal", "slowcuring" }) do
  -- the player changes mindseye in game in the curingset read after the
  -- login check and before keeping the game's numbers: the edit reaches
  -- both curingsets, and is the game's number by then, so it stays
  local g, game = cloakplaces()
  local mine = mindseyeedit(g, game, set)
  local first = set == "slowcuring" and "normal" or "slowcuring"
  g.svo.sys.sync = set == "slowcuring"
  g.login()
  g.sent(true)
  g.line("You will now cure using the " .. first .. " set.")
  g.lines(g.model.list(first))
  g.line("You will now cure using the " .. set .. " set.")
  g.lines(g.model.list(set))
  g.deflist(set)
  local later = mine + 7
  game.active = set
  game.edit(g, "mindseye", later)
  playout(g, game)
  eq(defmode(g).mindseye .. " " .. game.normal.mindseye .. " " .. game.slowcuring.mindseye,
    later .. " " .. later .. " " .. later, "this test's premise: the edit in game is in the table and both curingsets ("
    .. set .. ")")
  g.sk.serverdefs_keepgame(set)
  g.svo.sys.sync = false
  g.line(SWITCH_NORMAL)
  game.active = "normal"
  playout(g, game)
  eq(defmode(g).mindseye, later, "keeping the game's numbers after an edit in game keeps the edit (" .. set .. ")")
  eq(game.normal.mindseye .. " " .. game.slowcuring.mindseye, later .. " " .. later,
    "and both curingsets have it, the one read too (" .. set .. ")")
end

-- whether the sync has a record of a number for a defence in either curingset
local function defrecorded(sk, action)
  for _, root in ipairs({ sk.priochangecache, sk.priochangecache.slowcuring or {} }) do
    for _, balance in ipairs(sk.syncbalances) do
      if root[balance] and root[balance][action] ~= nil then return true end
    end
  end
  return false
end

for _, set in ipairs({ "normal", "slowcuring" }) do
  -- the switch to custom reads mindseye at 5 on the game's list in the
  -- curingset in use, where svof doesn't keep it. Keepup decides what is on
  -- the list, so the switch keeps the 5 and takes it off in both curingsets,
  -- and keeping it up later gives both curingsets the 5
  local other = set == "slowcuring" and "normal" or "slowcuring"
  local g = new_game()
  function g.confirm(name, number)
    g.line(("You have set the '%s' affliction to the %d priority."):format(name, number))
  end
  local game = new_defgame()
  local svo, sk = g.svo, g.sk
  svo.defs.mode = "combat"
  svo.serverignore.mindseye = true
  check("this test's premise: mindseye isn't on keepup in combat mode (" .. set .. ")",
    svo.dict.mindseye ~= nil and not svo.defkeepup.combat.mindseye)
  svo.sys.sync = set == "slowcuring"
  game[set].mindseye = 5
  g.mode("custom")
  g.sent(true)
  g.line("You will now cure using the " .. other .. " set.")
  g.lines(other == "slowcuring" and LIST_SLOW or LIST_PLAIN)
  g.line("You will now cure using the " .. set .. " set.")
  g.lines(set == "slowcuring" and LIST_SLOW or LIST_PLAIN)
  g.line("Your defence priorities for curing set " .. set .. ":")
  g.line(("%-18s: %d"):format("mindseye", 5))
  g.line("", true)
  game.active = set
  check("the switch's takeoffs wait for the game's confirmations, so those are svof's own (" .. set .. ")",
    sk.serverdefs_pending.normal.mindseye ~= nil and sk.serverdefs_pending.slowcuring.mindseye ~= nil)
  local to = defsent(playout(g, game), "mindseye", set)
  check("and none is left waiting once confirmed (" .. set .. ")",
    sk.serverdefs_pending.normal.mindseye == nil and sk.serverdefs_pending.slowcuring.mindseye == nil)
  eq(defmode(g).mindseye, 5, "the switch takes mindseye's 5 as the player's, off keepup too, and its own "
    .. "confirmations of the takeoff keep it (" .. set .. ")")
  eq(table.concat(to.normal, " ") .. " / " .. table.concat(to.slowcuring, " "), "reset / reset",
    "and takes it off the server's list in both curingsets, as keepup decides (" .. set .. ")")
  eq(tostring(game.normal.mindseye) .. " " .. tostring(game.slowcuring.mindseye), "0 0",
    "so the game has it in neither (" .. set .. ")")
  check("the switch keeps no record of it as sent, as svof doesn't keep it on the server's list (" .. set .. ")",
    not defrecorded(sk, "mindseye"))
  svo.defs.keepup("mindseye", true)
  sk.priochangetimer = true
  sk.updateserversideprios()
  sk.serverdefs_sendall()
  playout(g, game)
  eq(game.normal.mindseye .. " " .. game.slowcuring.mindseye, "5 5",
    "keeping it up after the switch took it off sends both curingsets its number (" .. set .. ")")
  svo.sys.sync = false
end

for _, set in ipairs({ "normal", "slowcuring" }) do
  -- mindseye goes off keepup with the sync yet to take it off the server's
  -- list, so the sync still has a record of what it sent, and the player
  -- resets it in game in one curingset. The record goes with it: back on
  -- keepup, that curingset gets its place again
  local g, game = cloakplaces()
  local svo, sk = g.svo, g.sk
  svo.defkeepup.combat.mindseye, svo.serverignore.mindseye = true, true
  sk.serverdefs_sendall()
  playout(g, game)
  local places = tostring(game.normal.mindseye) .. " " .. tostring(game.slowcuring.mindseye)
  check("this test's premise: the game has mindseye in both curingsets (" .. set .. ")",
    (game.normal.mindseye or 0) > 0 and (game.slowcuring.mindseye or 0) > 0, places)
  check("this test's premise: the sync has a record of it (" .. set .. ")", defrecorded(sk, "mindseye"))
  svo.defkeepup.combat.mindseye = false
  svo.sys.sync = set == "slowcuring"
  game.active = set
  g.line("You will now cure using the " .. set .. " set.")
  game.edit(g, "mindseye", 0)
  check("the game resetting a defence off svof's list drops the sync's record of it (" .. set .. ")",
    not defrecorded(sk, "mindseye"))
  svo.defkeepup.combat.mindseye = true
  sk.serverdefs_sendall()
  playout(g, game)
  eq(tostring(game.normal.mindseye) .. " " .. tostring(game.slowcuring.mindseye), places,
    "so back on keepup, the curingset reset gets its place again (" .. set .. ")")
  svo.sys.sync = false
end

-- ===== vconfig slowcuringset: the curingset svof keeps the game on =====

do
  -- the line in vshow, in custom mode only, with a link that toggles it
  local g = new_game()
  local svo = g.svo
  local function shown(serverprios, slowcuringset)
    svo.conf.serverprios, svo.conf.slowcuringset = serverprios, slowcuringset
    local found, label = {}, nil
    local env = g.w.env
    local oldlink, oldfn = env.echoLink, svo.echofn
    env.echoLink = function(text, code)
      if code:find("slowcuringset", 1, true) then found[#found + 1] = text .. ": " .. code end
    end
    svo.echofn = function(text) if text:find("Slowcuring set", 1, true) then label = text end end
    svo.ashow()
    env.echoLink, svo.echofn = oldlink, oldfn
    return found, label
  end
  local mine, label = shown("custom", true)
  eq(#mine, 1, "vshow in custom mode has one line for slowcuringset")
  eq(mine[1], "enabled: svo.config.set('slowcuringset', false, true); svo.ashow()", "enabled, with a link to turn it off")
  eq(label, "Slowcuring set:   ", "its label is padded to 18 characters")
  mine = shown("custom", false)
  eq(mine[1], "disabled: svo.config.set('slowcuringset', true, true); svo.ashow()", "disabled, with a link to turn it on")
  mine = shown("auto", true)
  eq(#mine, 0, "vshow in auto mode has no such line")
  mine = shown(nil, true)
  eq(#mine, 0, "nor before a mode is chosen")
  mine = shown("custom", nil)
  eq(mine[1], "enabled: svo.config.set('slowcuringset', false, true); svo.ashow()", "vshow shows an option never saved as enabled")
  g.w.run("svo.config.set('slowcuringset', false, true)", "vshow link")
  eq(svo.conf.slowcuringset, false, "the link turns it off")
end

-- the curingsets the game was switched to, in order, and the one it ends on
local function switches(sent)
  local out = {}
  for set in sent:gmatch("curingset switch (%w+)") do out[#out + 1] = set end
  return table.concat(out, " "), out[#out]
end
-- the position of a command in what was sent, by its start
local function at(sent, command)
  return (sent:lower():find(command:lower(), 1, true))
end
-- whether both were sent, the first ahead of the second
local function before(sent, first, second)
  local a, b = at(sent, first), at(sent, second)
  return a ~= nil and b ~= nil and a < b
end
-- aeon or retardation starting or ending, as the game sets it off
local function aeon(g, on)
  g.svo.sys.sync = on
  g.svo.signals.sync:emit()
end

do
  -- the default, and the option off, in custom mode
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  eq(svo.conf.slowcuringset, true, "slowcuringset is on by default")
  check("the option exists", type(svo.config_dict.slowcuringset) == "table")
  g.sent()
  aeon(g, true)
  eq(switches(g.sent()), "slowcuring", "on: aeon switches the game to slowcuring")
  aeon(g, false)
  eq(switches(g.sent()), "normal", "and the end of it back to normal")

  svo.conf.slowcuringset = false
  aeon(g, true)
  local sent = g.sent()
  eq(switches(sent), "normal", "off: aeon keeps the game on normal")
  eq(sk.keptcuringset(), "normal", "and svof keeps it there")
  aeon(g, false)
  eq(switches(g.sent()), "normal", "off: the end of aeon has it on normal")

  -- the option changing during aeon moves the game at once
  svo.conf.slowcuringset = true
  aeon(g, true)
  g.sent()
  svo.config.set("slowcuringset", false, true)
  eq(switches(g.sent()), "normal", "turning it off during aeon moves the game to normal")
  check("and says so", g.echoed("Won't"))
  svo.config.set("slowcuringset", true, true)
  eq(switches(g.sent()), "slowcuring", "turning it on during aeon moves the game to slowcuring")
  aeon(g, false)
  g.sent()
  svo.config.set("slowcuringset", false, true)
  eq(switches(g.sent()), "normal", "turning it off outside aeon leaves the game on normal")
  svo.config.set("slowcuringset", true, true)
  eq(switches(g.sent()), "normal", "turning it on outside aeon leaves the game on normal")

  -- serverside off sends nothing
  aeon(g, true)
  svo.conf.serverside = false
  g.sent()
  svo.config.set("slowcuringset", false, true)
  eq(switches(g.sent()), "", "with serverside off, the option sends no switch")
end

do
  -- a saved config without the option, and the config loading over the defaults
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = nil
  svo.sys.sync = true
  eq(sk.keptcuringset(), "slowcuring", "an option never saved counts as on")
  svo.conf.slowcuringset, svo.conf.serverside, svo.conf.serverprios = false, false, "custom"
  eq(sk.keptcuringset(), "normal", "the kept set is worked out from the mode even with serverside off")
  svo.conf.serverside, svo.conf.serverprios, svo.conf.slowcuringset = true, "custom", nil
  svo.sys.sync = false
  svo.loader.config()
  eq(svo.conf.slowcuringset, true, "and the config loader sets it on")
  svo.conf.slowcuringset = false
  svo.loader.config()
  eq(svo.conf.slowcuringset, false, "but keeps it off when it was saved off")
end

do
  -- auto mode ignores it
  local g = new_game()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = false
  g.sent()
  aeon(g, true)
  eq(switches(g.sent()), "slowcuring", "auto: aeon switches to slowcuring, whatever the option says")
  eq(sk.keptcuringset(), "slowcuring", "and svof keeps it there")
  sk.resetserversideprios()
  local list, last = switches(g.sent())
  eq(list:match("^(%w+)") .. " " .. last, "slowcuring slowcuring", "auto: a class change starts and ends on slowcuring")
  g.sent()
  sk.sendpriocommand("curing priority paralysis 3", "normal")
  eq(switches(g.sent()), "normal slowcuring", "auto: the normal queue visits normal and comes back")
  aeon(g, false)
end

do
  -- custom's priority sends, with aeon on and the option off
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = false
  aeon(g, true)
  g.sent()
  sk.sendpriocommand("curing priority paralysis 3", "normal")
  local sent = g.sent()
  eq(switches(sent), "", "off, in aeon: the normal queue sends on the set the game is on")
  check("and sends the command", sets(sent, "paralysis", 3), sent)
  sk.sendpriocommand("curing priority paralysis 4", "slow")
  sent = g.sent()
  eq(switches(sent), "slowcuring normal", "off, in aeon: the slow queue visits slowcuring and returns to normal")
  check("with the command between", before(sent, "curingset switch slowcuring", "paralysis 4")
    and before(sent, "paralysis 4", "curingset switch normal"), sent)
  sk.sendpriocommand("curing priority paralysis 5", "current")
  sent = g.sent()
  eq(switches(sent), "", "off, in aeon: the current queue sends on the set the game is on")

  -- the game left on slowcuring: the next send puts it back
  g.line(SWITCH_SLOW)
  sk.sendpriocommand("curing priority paralysis 6", "normal")
  sent = g.sent()
  eq(switches(sent), "normal", "off, with the game's last word slowcuring: the normal queue switches to normal first")
  sk.sendpriocommand("curing priority paralysis 7", "current")
  g.line(SWITCH_SLOW)
  eq(switches(g.sent()), "normal", "and the current queue too")
  g.line(SWITCH_NORMAL)

  aeon(g, false)
  g.sent()
  svo.conf.slowcuringset = true
  aeon(g, true)
  g.sent()
  sk.sendpriocommand("curing priority paralysis 3", "normal")
  eq(switches(g.sent()), "normal slowcuring", "on, in aeon: the normal queue visits normal and returns to slowcuring")
  sk.sendpriocommand("curing priority paralysis 4", "slow")
  eq(switches(g.sent()), "slowcuring", "on, in aeon: the slow queue stays on slowcuring")
  sk.sendpriocommand("curing priority paralysis 5", "current")
  eq(switches(g.sent()), "", "on, in aeon: the current queue sends on the set the game is on")
  aeon(g, false)
end

for _, on in ipairs({ true, false }) do
  -- a class change in aeon
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = on
  aeon(g, true)
  g.sent()
  sk.resetserversideprios()
  local sent = g.sent()
  local _, last = switches(sent)
  eq(last, on and "slowcuring" or "normal", "a class change in aeon ends on " .. (on and "slowcuring" or "normal")
    .. " with the option " .. (on and "on" or "off"))
  eq(switches(sent):match("^(%w+)"), on and "slowcuring" or "normal", "and starts there")
  aeon(g, false)
  g.sent()
  sk.resetserversideprios()
  local list, last = switches(g.sent())
  eq(list:match("^(%w+)") .. " " .. last, "normal normal", "a class change outside aeon starts and ends on normal")
end

for _, on in ipairs({ true, false }) do
  -- the lists asked for: the one svof keeps the game on last
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = on
  aeon(g, true)
  g.sent()
  sk.serverprios_ask("login")
  local sent = g.sent()
  eq(switches(sent), on and "normal slowcuring" or "slowcuring normal",
    "the lists in aeon with the option " .. (on and "on" or "off") .. " end on the set svof keeps")
  aeon(g, false)
  g.sent()
  sk.serverprios_ask("login")
  eq(switches(g.sent()), "slowcuring normal", "the lists outside aeon end on normal")
end

do
  -- to custom during aeon with the option off ends on normal
  local g = new_game()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = false
  aeon(g, true)
  g.sent()
  g.mode("custom")
  local sent = g.sent(true)
  local _, last = switches(sent)
  eq(last, "normal", "going to custom in aeon with the option off ends on normal")
  g.answer(LIST_SLOW, LIST_PLAIN)
  eq(svo.serverprios.normal.paralysis ~= nil, true, "with the lists read")
end

for _, on in ipairs({ true, false }) do
  -- custom to auto during aeon: auto wants slowcuring, and the game may be on normal
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = on
  aeon(g, true)
  g.sent()
  g.w.advance(5)
  g.mode("auto")
  local sent = g.sent()
  local label = " (option " .. (on and "on" or "off") .. ")"
  local reset = at(sent, "curing PRIORITY RESET")
  check("to auto in aeon sends the reset on the slow queue" .. label, reset ~= nil, sent)
  local _, last = switches(reset and sent:sub(1, reset) or "")
  eq(last, "slowcuring", "the game is on slowcuring before the reset" .. label)
  local _, final = switches(sent)
  eq(final, "slowcuring", "and ends on slowcuring" .. label)
  eq(sk.keptcuringset(), "slowcuring", "auto keeps slowcuring" .. label)
end

do
  -- to auto and back during aeon with the option off
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  svo.conf.slowcuringset = false
  aeon(g, true)
  g.sent()
  g.w.advance(5)
  g.mode("auto")
  g.sent()
  g.mode("custom")
  g.sent(true)
  g.answer(LIST_SLOW, LIST_PLAIN)
  local _, last = switches(g.sent())
  eq(last, "normal", "back to custom in aeon with the option off ends on normal")
  aeon(g, false)
  eq(select(2, switches(g.sent())), "normal", "and the end of aeon leaves it there")
end

do
  -- the game left on slowcuring when the option went off with serverside off:
  -- the end of aeon sends nothing, and the next priority command brings it back
  local g = new_custom()
  local svo, sk = g.svo, g.sk
  aeon(g, true)
  g.sent()
  g.line(SWITCH_SLOW)
  svo.conf.serverside = false
  svo.conf.slowcuringset = false
  aeon(g, false)
  eq(switches(g.sent()), "", "this test's premise: nothing was sent with serverside off")
  svo.conf.serverside = true
  sk.sendpriocommand("curing priority paralysis 3", "normal")
  local sent = g.sent()
  eq(switches(sent), "normal", "a game left on slowcuring is put back on normal before a priority command")
  check("which follows", before(sent, "curingset switch normal", "paralysis 3"), sent)
end


do
  -- gaps: stack numbers at the switch to auto in aeon, a game whose last
  -- word isn't known, and serverside off
  local g = new_custom()
  local svo = g.svo
  svo.conf.slowcuringset = false
  aeon(g, true)
  g.sent()
  svo.serverprios.normal["unweavingbody(2)"] = 7
  svo.serverprios.stackignore = { unweavingbody = { [2] = true } }
  g.w.advance(5)
  g.mode("auto")
  local sent = g.sent()
  check("to auto in aeon with the option off, the ignored stack gets its number in normal",
    sets(sent, "unweavingbody2", 7) and before(sent, "curingset switch normal", "unweavingbody2"), sent)
  check("and the echo names the slowcuring set, which auto resets", g.echoed("gone from the slowcuring set"))

  local h = new_custom()
  h.svo.conf.slowcuringset = false
  aeon(h, true)
  h.sent()
  h.sk.serverread.active = nil
  h.sk.sendpriocommand("curing priority paralysis 3", "normal")
  eq(switches(h.sent()), "normal", "off, in aeon, with no last word from the game: a switch to normal before a command")
  h.sk.serverread.active = "normal"
  h.sk.sendpriocommand("curing priority paralysis 4", "current")
  eq(switches(h.sent()), "", "nor with the last word normal")

  local a = new_game()
  aeon(a, true)
  a.svo.conf.serverside = false
  a.sent()
  a.sk.sendpriocommand("curing priority paralysis 3", "normal")
  eq(switches(a.sent()), "", "serverside off: the normal queue wraps nothing in switches in aeon")
end

do
  -- aeon starting in auto, and custom chosen before the queued switch goes
  -- out: the game ends on normal, as the option says
  local g = new_game()
  local svo = g.svo
  svo.conf.slowcuringset = false
  g.sent()
  aeon(g, true)
  g.mode("custom")
  local _, last = switches(g.sent())
  eq(last, "normal", "custom chosen in the tick aeon starts, with the option off, ends on normal")
end

do
  -- serverside going on in auto mode during aeon resets slowcuring, which
  -- auto keeps, though custom mode with the option off left the game on normal
  local g = new_custom()
  local svo = g.svo
  svo.conf.slowcuringset = false
  aeon(g, true)
  g.w.advance(5)
  g.mode("auto")
  g.sent()
  svo.conf.serverside = false
  g.sent()
  svo.conf.serverside = true
  svo.signals["svo config changed"]:emit("serverside")
  local sent = g.sent()
  local reset = at(sent, "curing PRIORITY RESET")
  check("serverside on in auto in aeon resets", reset ~= nil, sent)
  eq(select(2, switches(sent:sub(1, reset or 1))), "slowcuring", "on slowcuring, with the option off")
end

do
  -- auto mode leaves a game the player put on slowcuring by hand alone
  local g = new_game()
  g.sent()
  g.line(SWITCH_SLOW)
  g.sk.sendpriocommand("curing priority paralysis 3", "normal")
  eq(switches(g.sent()), "", "auto, outside aeon: a game on slowcuring isn't moved before a priority command")
end

do
  -- aeon starting in custom with the option off, and auto chosen before the
  -- queued switch goes out: the game ends on slowcuring, as auto keeps it
  -- with the game's limit on priority commands used up, so the reset waits
  local g = new_custom()
  g.svo.conf.slowcuringset = false
  g.w.advance(5)
  g.sent()
  for n = 1, 4 do g.sk.sendpriocommand("curing priority paralysis " .. n, "normal") end
  g.sent(true)
  aeon(g, true)
  g.mode("auto")
  local _, last = switches(g.sent(true))
  eq(last, "slowcuring", "auto chosen in the tick aeon starts, with the option off, ends on slowcuring at once")
end

-- ===== quitting: qq and the end of the connection =====

-- g in combat mode with cloak on keepup, kelp to pre-cache and none held.
-- g.saved has the files svof saved and g.gmcp what it asked for over GMCP
local function quitter(g)
  local svo = g.svo
  g.saved, g.gmcp = {}, {}
  svo.tablesave = function(path) g.saved[path] = true return true end
  g.w.env.sendGMCP = function(what) g.gmcp[#g.gmcp + 1] = what end
  svo.sys.enabledgmcp, svo.sys.canoutr = true, true
  svo.defkeepup.combat.cloak, svo.serverignore.cloak = true, true
  -- the world only records events, and Mudlet hands this one back to svof
  local raise = g.w.env.raiseEvent
  g.w.env.raiseEvent = function(name, ...)
    raise(name, ...)
    if name == "svo switched defence mode" then svo.signals[name]:emit(...) end
  end
  svo.defs.switch("combat")
  -- 2 kelp to pre-cache in every mode, and no other herb
  for _, amounts in pairs(svo.rift.precachedata) do
    for name in pairs(amounts) do amounts[name] = 0 end
    amounts.kelp = 2
  end
  svo.rift.invcontents.kelp, svo.rift.riftcontents.kelp = 0, 100
  svo.rift.checkprecache()
  g.sent()
  g.w.echoes = {}
  return g
end

local function typed(g, what) g.svo.cnrl.processusercommand(what) end
local function saved(g)
  return g.saved["./svo/defup+keepup/keepup"] and g.saved["./svo/rift+inv/precachedata"]
end
-- the kelp in hand and in the rift
local function holding(g, held, stored)
  g.svo.rift.invcontents.kelp, g.svo.rift.riftcontents.kelp = held, stored
end
local function kelp(g) return g.svo.myinv.kelp .. " " .. g.svo.myrift.kelp end

for _, command in ipairs({ "qq", "quit" }) do
  local g, twin = quitter(new_custom()), quitter(new_custom())
  local svo = g.svo
  -- unpaused, so that anything kicking the gnomes would take herbs out
  svo.conf.paused, twin.svo.conf.paused = false, false
  check(command .. ": this test's premise: custom mode, and the pre-cache wants herbs",
    g.sk.customserverprios() and svo.rift.doprecache)
  typed(g, command)
  local sent = g.sent()
  twin.svo.QQ()
  eq(sent, twin.sent(), command .. " in custom mode sends only what saving does")
  eq(svo.defs.mode, "combat", command .. " stays in the defence mode")
  check(command .. " changes nothing on the game's lists and takes nothing out",
    not sent:lower():find("curing priority", 1, true) and not sent:find("curingset", 1, true)
    and not sent:find("outr", 1, true), sent)
  check(command .. " saves the settings", saved(g))
  eq(table.concat(g.gmcp, " "), "", command .. " asks for nothing over GMCP")
  eq(svo.sk.inring, nil, command .. " puts nothing away")
  check(command .. " says what it does", g.echoed("You stay in combat defence mode.")
    and not g.echoed("Saving your settings"))
  local quits = 0
  for _, e in ipairs(g.w.events) do
    if e.name == "svo quit" then quits = quits + 1 end
  end
  eq(quits, 1, command .. ' raises "svo quit"')
  svo.make_gnomes_work()
  check(command .. ": this test's premise: a herb can be taken out", g.sent():find("outr", 1, true) ~= nil)
end

-- every other case goes to empty, and what that mode puts up on defup or
-- keeps up still goes up
for _, case in ipairs({ { "auto mode", "auto", true }, { "custom with serverside off", "custom", false },
  { "auto with serverside off", "auto", false } }) do
  local serverprios, serverside = case[2], case[3]
  for _, list in ipairs({ "defkeepup", "defdefup" }) do
    local how = case[1] .. ", kola on empty's " .. list
    local function game()
      local g = quitter(serverprios == "custom" and new_custom() or new_game())
      local svo = g.svo
      svo[list].empty.kola, svo.serverignore.kola = true, true
      svo.rift.invcontents.kola, svo.rift.riftcontents.kola = 1, 50
      svo.conf.serverprios, svo.conf.serverside = serverprios, serverside
      -- as serverside going on or off; on, it puts cloak on the game's list
      svo.signals["svo config changed"]:emit("serverside")
      svo.conf.paused = false
      svo.make_gnomes_work()
      g.before = g.sent()
      g.w.echoes = {}
      return g
    end
    local g, twin = game(), game()
    local svo = g.svo
    typed(g, "qq")
    local sent = g.sent()
    eq(svo.defs.mode, "empty", how .. ": qq goes to empty mode")
    check(how .. ": and says so", g.echoed("Going into empty defs mode."))
    check(how .. ": and saves the settings", saved(g))
    eq(table.concat(g.gmcp, " "), "", how .. ": and asks for nothing over GMCP")
    eq(svo.sk.inring, nil, how .. ": and puts nothing away")
    -- the two steps qq takes
    twin.svo.QQ()
    twin.svo.defs.switch("empty")
    eq(sent, twin.sent(), how .. ": and sends what those steps send")
    if serverside then
      check(how .. ": this test's premise: cloak is on the game's list and kola isn't",
        g.before:find(" cloak %d") ~= nil and not g.before:find(" kola %d"), g.before)
      check(how .. ": kola goes on the game's list", sent:find(" kola %d") ~= nil, sent)
      check(how .. ": and the old mode's comes off", sent:find(" cloak reset", 1, true) ~= nil, sent)
    else
      check(how .. ": this test's premise: svof doesn't put kola up before qq",
        not g.before:find("eat kola", 1, true), g.before)
      check(how .. ": svof eats it", sent:find("eat kola", 1, true) ~= nil, sent)
    end
  end
end

do
  local g = quitter(new_custom())
  check("this test's premise: svof is paused", g.svo.conf.paused)
  typed(g, "qq")
  eq(g.svo.defs.mode, "combat", "qq in custom mode stays in the defence mode while paused too")
end

do
  -- in the news reader, qq isn't svof's
  local g = quitter(new_custom())
  local svo = g.svo
  svo.innews = true
  for _, serverside in ipairs({ true, false }) do
    svo.conf.serverside = serverside
    typed(g, "qq")
    typed(g, "quit")
  end
  eq(svo.defs.mode, "combat", "qq in the news reader does nothing")
  eq(#g.w.echoes, 0, "and says nothing")
  eq(next(g.saved), nil, "and saves nothing")
  eq(g.sent(), "\n\n", "and sends nothing")
end

-- the handlers for the end of the connection that haven't been killed
local function disconnecthandlers(g)
  local found = {}
  for _, h in ipairs(g.w.handlers) do
    if h.name == "sysDisconnectionEvent" and not h.killed then found[#found + 1] = h end
  end
  return found
end
local function disconnect(g)
  for _, h in ipairs(disconnecthandlers(g)) do h.f("sysDisconnectionEvent") end
end
local function login(g)
  -- the prompt's handler for the name uses 5.1's loadstring
  g.w.env.loadstring = g.w.env.loadstring or g.w.env.load
  g.svo.signals.gmcpcharname:emit()
end

-- some of the items in an answer the game gave to IRE.Rift.Request
local RIFTLIST = {
  { name = "hawthorn", desc = "hawthorn", amount = "874" },
  { name = "restoration", desc = "a salve of restoration", amount = "790" },
  { name = "stone", desc = "stone", amount = "97" },
  { name = "monkshood", desc = "the venom monkshood", amount = "1000" },
  { name = "antimony", desc = "antimony", amount = "12" },
  { name = "lumic moss", desc = "lumic moss", amount = "101" },
  { name = "immunity", desc = "an elixir of immunity", amount = "714" },
  { name = "kola", desc = "kola", amount = "670" },
  { name = "kelp", desc = "kelp", amount = "0" },
  { name = "sileris", desc = "sileris", amount = "332" },
  { name = "myrrh", desc = "myrrh gum", amount = "1689" },
  { name = "moss", desc = "irid", amount = "1812" },
}
-- the game's answer, as Mudlet passes it on
local function answer(g, list)
  g.w.env.gmcp.IRE = { Rift = { List = list or RIFTLIST } }
  g.svo.gevents("gmcp.IRE.Rift", "gmcp.IRE.Rift.List")
end
-- svof's intlen, which the herbstat window uses, needs math.log10
local function with_log10(g)
  local math_ = g.w.env.math
  if not math_.log10 then
    g.w.env.math = setmetatable({ log10 = function(x) return math.log(x, 10) end }, { __index = math_ })
  end
end

for _, case in ipairs({ { "custom mode", "custom", true }, { "auto mode", "auto", true },
  { "serverside off", "auto", false } }) do
  local g = quitter(case[2] == "custom" and new_custom() or new_game())
  g.svo.conf.serverside = case[3]
  holding(g, 3, 100)
  typed(g, "qq")
  g.sent()
  eq(kelp(g), "3 100", case[1] .. ": qq moves no herb counts, as the quit can be cancelled")
  disconnect(g)
  eq(kelp(g), "0 100", case[1] .. ": and the end of the connection then empties the hands")
end

do
  local g = quitter(new_custom())
  local svo = g.svo
  for _, herb in ipairs(svo.rift.allherbs) do
    svo.rift.invcontents[herb], svo.rift.riftcontents[herb] = 2, 10
  end
  svo.rift.checkprecache()
  eq(svo.rift.doprecache, false, "this test's premise: with 2 kelp in hand the pre-cache wants nothing")
  g.sent()
  disconnect(g)
  eq(g.sent(), "\n\n", "the end of the connection sends nothing")
  eq(table.concat(g.gmcp, " "), "", "nor asks for anything over GMCP")
  eq(svo.rift.doprecache, false, "nor runs the pre-cache")
  local function miscounted()
    local wrong = {}
    for _, herb in ipairs(svo.rift.allherbs) do
      if svo.rift.invcontents[herb] ~= 0 or svo.rift.riftcontents[herb] ~= 10 then
        wrong[#wrong + 1] = herb
      end
    end
    return table.concat(wrong, " ")
  end
  eq(miscounted(), "", "no herb is in hand, and the counts in the rift are as they were")
  login(g)
  eq(svo.defs.mode, "basic", "this test's premise: the login goes to basic mode")
  eq(miscounted(), "", "a login leaves the counts until the game answers")
  svo.rift.checkprecache()
  eq(svo.rift.doprecache, true, "the pre-cache, checked after a login, wants herbs again")
  answer(g)
  eq(kelp(g) .. " " .. svo.myrift.kola, "0 0 670", "and then they are the game's")
end

do
  -- none in the rift until the game counts the herbs that were in hand
  local g = quitter(new_custom())
  local svo = g.svo
  svo.rift.invcontents.kelp, svo.rift.riftcontents.kelp = 3, 0
  svo.rift.checkprecache()
  eq(svo.rift.doprecache, false, "this test's premise: nothing to take out before the disconnect")
  disconnect(g)
  login(g)
  answer(g, { { name = "kelp", desc = "kelp", amount = "3" } })
  eq(kelp(g), "0 3", "the herbs that were in hand are in the game's count")
  svo.rift.checkprecache()
  eq(svo.rift.doprecache, true, "and are wanted after the login")
end

for _, relogin in ipairs({ false, true }) do
  local g = quitter(new_custom())
  g.svo.sys.enabledgmcp = relogin
  local out = {}
  g.w.env.sendGMCP = function(what) out[#out + 1] = what end
  g.w.env.send = function(what) out[#out + 1] = what end
  login(g)
  -- where each was first sent
  local at, requests = {}, 0
  for i, sent in ipairs(out) do
    at[sent] = at[sent] or i
    if sent == "IRE.Rift.Request" then requests = requests + 1 end
  end
  eq(requests, 1, (relogin and "a later login" or "the first login") .. " asks for the rift's contents once")
  local supports, request, blank = at['Core.Supports.Add ["IRE.Rift 1"] '], at["IRE.Rift.Request"], at["\n"]
  check("after asking for the module, and before the blank line that makes the game answer",
    supports ~= nil and request ~= nil and blank ~= nil and supports < request and request < blank,
    table.concat(out, " | "))
end

check("svof listens for the rift's GMCP events",
  readfile("src/scripts/svo (core)/Event handlers/scripts.json"):find('"gmcp.IRE.Rift"', 1, true) ~= nil)

do
  local g = quitter(new_custom())
  local svo = g.svo
  local shown
  svo.riftlabel = { hidden = false }
  g.w.env.echo = function(window, text) if window == "svo.riftlabel" then shown = text end end
  with_log10(g)
  for _, herb in ipairs(svo.rift.allherbs) do svo.rift.riftcontents[herb] = 7 end
  svo.rift.invcontents.kelp, svo.rift.invcontents.irid = 3, 2
  answer(g)
  eq(svo.rift.riftcontents.irid, 1812, "irid's count is the one the game calls moss, not lumic moss's")
  local listed = { antimony = 12, hawthorn = 874, irid = 1812, kelp = 0, kola = 670, myrrh = 1689, sileris = 332 }
  local wrong = {}
  for _, herb in ipairs(svo.rift.allherbs) do
    if svo.rift.riftcontents[herb] ~= (listed[herb] or 0) then wrong[#wrong + 1] = herb end
  end
  eq(table.concat(wrong, " "), "", "the counts in the rift are the game's, and a herb it doesn't list has none")
  eq(svo.rift.invcontents.kelp .. " " .. svo.rift.invcontents.irid, "3 2", "the counts in hand don't change")
  check("svo.myrift and svo.me see the answer",
    svo.myrift == svo.rift.riftcontents and svo.me.riftcontents == svo.rift.riftcontents and svo.myrift.irid == 1812)
  check("the herbstat window shows it",
    shown ~= nil and shown:find(">irid</font>[^<]-2<font[^>]*>/</font>1812 ") ~= nil, shown)

  svo.rift.riftcontents.kelp = 5
  shown = nil
  g.w.env.gmcp.IRE.Rift.Change = { name = "kelp", desc = "kelp", amount = "9" }
  local ok, err = pcall(svo.gevents, "gmcp.IRE.Rift", "gmcp.IRE.Rift.Change")
  check("a change to the rift raises nothing", ok, err)
  eq(kelp(g) .. " " .. tostring(shown), "3 5 nil", "and changes nothing")
end

-- applying sileris or quicksilver
do
  local g = quitter(new_custom())
  local svo = g.svo
  -- what the lines' triggers run
  local function apply(f, line)
    g.w.env.line = line
    svo.defs[f]()
  end
  for _, case in ipairs({
    { "sileris_start", "You apply a quicksilver droplet to yourself.", "quicksilver", "sileris" },
    { "sileris_start", "You apply a sileris berry to yourself.", "sileris", "quicksilver" },
    { "sileris_slickness", "You are too slick for the quicksilver to take hold, and it is wasted.", "quicksilver", "sileris" },
    { "sileris_slickness", "You are too slick for the berry juice to take hold, and it is wasted.", "sileris", "quicksilver" },
  }) do
    local f, line, used, other = case[1], case[2], case[3], case[4]
    -- applying it with held of it and 3 of the other in hand, what is left of each
    local function left(held)
      svo.rift.invcontents[used], svo.rift.invcontents[other] = held, 3
      apply(f, line)
      return svo.rift.invcontents[used] .. " " .. svo.rift.invcontents[other]
    end
    svo.conf.arena = false
    eq(left(3), "2 3", line .. " takes one off that herb's count in hand")
    eq(left(0), "0 3", line .. " takes the count no lower than 0")
    svo.conf.arena = true
    eq(left(3), "3 3", line .. " takes nothing off in the arena")
  end

  svo.conf.arena = false
  svo.rift.invcontents.quicksilver, svo.rift.invcontents.sileris = 3, 3
  apply("sileris_finished", "The quicksilver hardens into a supple metallic shell.")
  apply("sileris_finished", "The sileris berry juice hardens into a supple purple shell.")
  eq(svo.rift.invcontents.quicksilver .. " " .. svo.rift.invcontents.sileris, "3 3",
    "the lines saying they hardened take nothing more off")

  local shown
  svo.riftlabel = { hidden = false }
  g.w.env.echo = function(window, text) if window == "svo.riftlabel" then shown = text end end
  with_log10(g)
  svo.rift.invcontents.sileris, svo.rift.riftcontents.sileris = 3, 10
  apply("sileris_start", "You apply a sileris berry to yourself.")
  check("the herbstat window shows the one gone",
    shown ~= nil and shown:find(">sileris</font>[^<]-2<font[^>]*>/</font>10 ") ~= nil, shown)

  svo.rift.precache.kelp, svo.rift.precache.quicksilver = 0, 1
  svo.rift.invcontents.quicksilver, svo.rift.riftcontents.quicksilver = 1, 10
  svo.rift.checkprecache()
  eq(svo.rift.doprecache, false, "this test's premise: the quicksilver to pre-cache is in hand")
  apply("sileris_start", "You apply a quicksilver droplet to yourself.")
  eq(svo.rift.doprecache, true, "applying it makes svof want another")
end

do
  -- a class change runs the loader again
  local g = quitter(new_custom())
  local svo = g.svo
  -- no time passes after it, so nothing serverside queued goes out
  svo.classchange("Druid")
  eq(svo.me.class, "Druid", "this test's premise: the class changed")
  eq(#disconnecthandlers(g), 1, "a class change leaves one handler for the end of the connection")
  check("which stays after it has run", disconnecthandlers(g)[1] and not disconnecthandlers(g)[1].oneshot)
  svo.rift.invcontents.kelp, svo.rift.riftcontents.kelp = 3, 10
  disconnect(g)
  eq(svo.rift.invcontents.kelp .. " " .. svo.rift.riftcontents.kelp, "0 10", "which works on the counts in use")
  svo.rift.invcontents.kelp = 2
  disconnect(g)
  eq(svo.rift.invcontents.kelp .. " " .. svo.rift.riftcontents.kelp, "0 10", "and works again the next time")
  check("as svo.myinv and svo.myrift see them",
    svo.myinv == svo.rift.invcontents and svo.myrift == svo.rift.riftcontents)
  check("and svo.me, whose counts INFO RIFT clears",
    svo.me.invcontents == svo.rift.invcontents and svo.me.riftcontents == svo.rift.riftcontents)
end

do
  local g = quitter(new_custom())
  local svo = g.svo
  svo.conf.paused = false
  check("this test's premise: the pre-cache wants herbs", svo.rift.doprecache)
  disconnect(g)
  eq(g.sent(), "\n\n", "the end of the connection sends nothing, unpaused with herbs wanted")
  svo.make_gnomes_work()
  check("this test's premise: a herb can be taken out", g.sent():find("outr", 1, true) ~= nil)
end

do
  -- the herbstat window
  local g = quitter(new_custom())
  g.svo.riftlabel = { hidden = false }
  holding(g, 3, 100)
  local shown
  g.w.env.echo = function(window, text) if window == "svo.riftlabel" then shown = text end end
  with_log10(g)
  disconnect(g)
  check("the herbstat window shows the new counts",
    shown ~= nil and shown:find(">kelp</font>[^<]-0<font[^>]*>/</font>100 ") ~= nil, shown)
  holding(g, 2, 80)
  g.svo.classchange("Druid")
  eq(g.svo.me.class, "Druid", "this test's premise: the class changed with the herbstat window open")
  check("after a class change, the herbstat window shows the herbs still in hand",
    shown ~= nil and shown:find(">kelp</font>[^<]-2<font[^>]*>/</font>80 ") ~= nil, shown)
end

-- a svof that starts from the rift files in files, by path, and saves them
-- there through its own svo.tablesave
local function with_files(files)
  -- with g.unwritable, the rift files can't be written
  local g = {}
  -- run ahead of svof's first script, as systemstart loads the files
  package.loaded.quit_files = function(env)
    -- as in Mudlet before the game has sent anything over GMCP
    env.gmcp = {}
    local open = env.io.open
    env.lfs.attributes = function(path) return files[path] and { mode = "file" } or nil end
    env.table.load = function(path, into)
      for k, v in pairs(files[path]) do into[k] = env.svo.deepcopy(v) end
    end
    env.table.pickle = function(t, file) files[file.path] = env.svo.deepcopy(t) end
    env.io.open = function(path, mode)
      if mode == "w" and path:find("/rift+inv/", 1, true) then
        if g.unwritable then return nil, "no space" end
        return { path = path, write = function() end, close = function() end }
      end
      return open(path, mode)
    end
  end
  local w = world.new({ class = "Magi", patch = function(name, src)
    if name ~= "svo (core)/Create_Svof_namespace.lua" then return end
    return "package.loaded.quit_files(_G)\n" .. src
  end })
  -- the prompt's handler for the name uses 5.1's loadstring
  w.env.loadstring = w.env.loadstring or w.env.load
  g.w, g.svo = w, w.svo
  return g
end

-- Mudlet closing raises sysExitEvent, which saves, and no sysDisconnectionEvent
for _, how in ipairs({ "in the countdown after qq", "while connected" }) do
  local files = {}
  local g = with_files(files)
  holding(g, 3, 100)
  if how ~= "while connected" then typed(g, "qq") end
  g.svo.savesettings()
  check(how .. ": this test's premise: the herbs are saved as held",
    files["./svo/rift+inv/inv"] ~= nil and files["./svo/rift+inv/inv"].kelp == 3)
  local nextstart = with_files(files)
  eq(kelp(nextstart), "0 100", how .. ": the next start takes the hands as empty")

  files["./svo/rift+inv/inv"] = nil
  eq(kelp(with_files(files)), "0 100", how .. ": with no inv file, none is held")
  files["./svo/rift+inv/rift"] = nil
  eq(kelp(with_files(files)), "0 0", how .. ": with neither file, there are none")
end

do
  local files = {}
  local g = with_files(files)
  local svo = g.svo
  g.w.env.gmcp.Char = { Name = { name = "Someone", fullname = "Someone" } }
  holding(g, 3, 100)
  svo.classchange("Druid")
  eq(svo.me.class, "Druid", "this test's premise: the class changed")
  eq(kelp(g), "3 100", "a class change while logged in leaves the herbs in hand")
  local asked = 0
  g.w.env.sendGMCP = function(what) if what == "IRE.Rift.Request" then asked = asked + 1 end end
  svo.signals.enablegmcp:emit()
  eq(asked, 1, "a login after a class change asks for the rift's contents")
  answer(g)
  eq(kelp(g) .. " " .. svo.myrift.kola, "3 0 670", "and svof reads the answer")
  eq(svo.rift.keptcounts, nil, "and keeps no counts aside once svof has started again")
  -- other counts each time, so that keeping an earlier change's doesn't pass
  holding(g, 2, 90)
  svo.classchange("Magi")
  eq(svo.me.class, "Magi", "this test's premise: the class changed again")
  eq(kelp(g), "2 90", "and so does a second one")
  holding(g, 1, 80)
  g.w.env.gmcp.Char = nil
  svo.classchange("Druid")
  eq(svo.me.class, "Druid", "this test's premise: the class changed with no character name from GMCP")
  eq(kelp(g), "1 80", "and so does one with no character name from GMCP")
  holding(g, 5, 70)
  -- as if a class change had stopped before svof started again
  svo.rift.keptcounts = { invcontents = { kelp = 5 } }
  disconnect(g)
  eq(kelp(g), "0 70", "the end of the connection then empties the hands")
  eq(svo.rift.keptcounts, nil, "and drops the counts a class change left aside")
  svo.savesettings()
  eq(kelp(with_files(files)), "0 70", "and the next start has the same")
end

do
  local files = {}
  local g = with_files(files)
  local svo = g.svo
  holding(g, 3, 100)
  svo.savesettings()
  holding(g, 0, 90)
  g.unwritable = true
  svo.classchange("Druid")
  eq(svo.me.class, "Druid", "this test's premise: the class changed with the rift files unwritable")
  check("this test's premise: the saved inv file still says 3", files["./svo/rift+inv/inv"].kelp == 3)
  eq(kelp(g), "0 90", "a class change keeps the herb counts when the rift files can't be written")
end

do
  local g = quitter(new_custom())
  local svo = g.svo
  -- a name that allherbs lists twice keeps the later count
  local held, stored = {}, {}
  for i, herb in ipairs(svo.rift.allherbs) do
    held[herb], stored[herb] = i, 100 + i
    svo.rift.invcontents[herb], svo.rift.riftcontents[herb] = i, 100 + i
  end
  svo.classchange("Druid")
  eq(svo.me.class, "Druid", "this test's premise: the class changed with every herb counted")
  local wrong = {}
  for herb in pairs(held) do
    if svo.myinv[herb] ~= held[herb] or svo.myrift[herb] ~= stored[herb] then wrong[#wrong + 1] = herb end
  end
  table.sort(wrong)
  eq(table.concat(wrong, " "), "", "a class change keeps the count of every herb and mineral, in hand and in the rift")
end

do
  -- unpaused with the herbs the pre-cache wants in hand, a class change takes none out
  local g = with_files({})
  local svo = g.svo
  g.w.env.gmcp.Char = { Name = { name = "Someone", fullname = "Someone" } }
  svo.sys.canoutr, svo.conf.paused = true, false
  for _, amounts in pairs(svo.rift.precachedata) do
    for name in pairs(amounts) do amounts[name] = 0 end
    amounts.kelp = 2
  end
  svo.defs.switch("basic", false, true)
  holding(g, 2, 100)
  local mark = #g.w.sent
  local function sent()
    g.w.advance(5)
    return table.concat(g.w.sent, " | ", mark + 1)
  end
  svo.classchange("Druid")
  eq(svo.me.class, "Druid", "this test's premise: the class changed unpaused")
  eq(svo.rift.doprecache, false, "a class change with the pre-cache's herbs in hand wants none")
  local out = sent()
  check("and takes none out", not out:find("outr", 1, true), out)
  mark = #g.w.sent
  answer(g, { { name = "kelp", desc = "kelp", amount = "100" } })
  svo.make_gnomes_work()
  out = sent()
  check("nor wants any once the rift's contents arrive", not svo.rift.doprecache)
  check("or takes any out then", not out:find("outr", 1, true), out)
  holding(g, 0, 100)
  svo.rift.checkprecache()
  svo.make_gnomes_work()
  check("this test's premise: the pre-cache still works after it", sent():find("outr", 1, true) ~= nil)
end

-- ===== the pre-cache at a mode change and when the rift's contents arrive =====

-- svof in basic mode, unpaused, that can take herbs out, with none in hand, 100
-- elm and kelp in the rift, and 2 elm to pre-cache in combat mode alone. In
-- custom mode unless another game is given
local function elm_in_combat(g)
  g = g or new_custom()
  local svo = g.svo
  svo.sys.enabledgmcp, svo.sys.canoutr, svo.conf.paused = true, true, false
  for _, amounts in pairs(svo.rift.precachedata) do
    for name in pairs(amounts) do amounts[name] = 0 end
  end
  svo.rift.precachedata.combat.elm = 2
  for _, herb in ipairs({ "elm", "kelp" }) do
    svo.rift.invcontents[herb], svo.rift.riftcontents[herb] = 0, 100
  end
  svo.defs.switch("basic")
  svo.make_gnomes_work()
  g.sent()
  check("this test's premise: basic mode wants no herbs", not svo.rift.doprecache)
  return g
end

do
  -- after a login with the connection dropped and Mudlet left open, where the
  -- rift had none until the game counted the herbs that were in hand
  local g = elm_in_combat()
  local svo = g.svo
  svo.rift.precachedata.basic.kelp = 2
  svo.rift.invcontents.kelp, svo.rift.riftcontents.kelp = 2, 0
  -- with 100 elm in the rift, combat's amounts would want some
  svo.defs.mode = "combat"
  disconnect(g)
  login(g)
  eq(svo.defs.mode, "basic", "this test's premise: the login goes to basic mode")
  check("this test's premise: nothing to take out before the rift's contents arrive",
    not svo.rift.doprecache and not g.sent():find("outr", 1, true))
  answer(g, { { name = "kelp", desc = "kelp", amount = "2" } })
  eq(svo.rift.doprecache, true, "the rift's contents arriving make the pre-cache want herbs")
  svo.make_gnomes_work()
  local sent = g.sent()
  check("and they are taken out", sent:find("outr 2 kelp", 1, true) ~= nil, sent)
end

for _, case in ipairs({ { "custom mode", "custom", true }, { "auto mode", "auto", true },
  { "serverside off", "auto", false } }) do
  local g = case[2] == "custom" and new_custom() or new_game()
  g.svo.conf.serverside = case[3]
  elm_in_combat(g)
  g.svo.defs.switch("combat")
  local sent = g.sent()
  check(case[1] .. ": switching to a mode with herbs to pre-cache takes them out",
    sent:find("outr 2 elm", 1, true) ~= nil, sent)
end

do
  local g = elm_in_combat()
  g.svo.defs.quietswitch("combat")
  -- as the next prompt does
  g.svo.make_gnomes_work()
  local sent = g.sent()
  check("so does a quiet switch, at the next prompt", sent:find("outr 2 elm", 1, true) ~= nil, sent)
end

for _, switch in ipairs({ "switch", "quietswitch" }) do
  local g = elm_in_combat()
  local svo = g.svo
  svo.rift.invcontents.elm = 2
  svo.defs[switch]("combat")
  svo.make_gnomes_work()
  local sent = g.sent()
  check(switch .. " to a mode whose herbs are in hand takes none out",
    not svo.rift.doprecache and not sent:find("outr", 1, true), sent)
end

for _, before in ipairs({ "basic", "combat" }) do
  -- as a starburst does, when a player can't afford anything extra, and qq in
  -- auto mode
  local g = elm_in_combat()
  local svo = g.svo
  local how = "switching to empty from " .. before .. " mode"
  -- paused, so that the herbs the mode before wanted aren't taken out yet
  svo.conf.paused = true
  svo.defs.switch(before)
  svo.rift.checkprecache()
  eq(svo.rift.doprecache, before == "combat", how .. ": this test's premise: what that mode wants")
  g.sent()
  svo.defs.switch("empty")
  eq(svo.rift.doprecache, false, how .. " wants no herbs")
  svo.conf.paused = false
  svo.make_gnomes_work()
  local sent = g.sent()
  check(how .. " takes none out", not sent:find("outr", 1, true), sent)
end

do
  local g = elm_in_combat()
  local svo = g.svo
  svo.defs.switch("combat")
  svo.rift.checkprecache()
  eq(svo.rift.doprecache, true, "this test's premise: combat mode wants elm")
  g.sent()
  answer(g, { { name = "elm", desc = "elm", amount = "0" } })
  eq(svo.rift.doprecache, false, "a herb with none in the rift isn't wanted once the rift's contents arrive")
end

do
  -- eating for a defence while svof is still starting counts the herbs in hand
  local files = {}
  local g = with_files(files)
  local svo = g.svo
  -- the keepup lists too have to come back after the class change
  svo.tablesave = function(path, t) files[path] = svo.deepcopy(t) return true end
  g.w.env.gmcp.Char = { Name = { name = "Someone", fullname = "Someone" } }
  svo.conf.serverside = false
  svo.signals["svo config changed"]:emit("serverside")
  svo.sys.enabledgmcp, svo.sys.canoutr = true, true
  for _, amounts in pairs(svo.rift.precachedata) do
    for name in pairs(amounts) do amounts[name] = 0 end
    amounts.kola = 2
  end
  svo.defs.switch("basic", false, true)
  svo.defkeepup.basic.kola, svo.serverignore.kola = true, true
  svo.rift.invcontents.kola, svo.rift.riftcontents.kola = 2, 50
  svo.conf.paused = false
  g.w.advance(5)
  local mark = #g.w.sent
  svo.classchange("Druid")
  g.w.advance(0)
  local out = table.concat(g.w.sent, " | ", mark + 1)
  check("a class change that eats a herb for a defence replaces that one herb",
    out:find("eat kola", 1, true) and out:find("outr 1 kola", 1, true), out)
end

-- installing svof while logged in: the old package's uninstall saves and
-- clears svo.systemloaded, and the new one starts svof again
local UNINSTALL = "src/scripts/svo (core)/Load & init/svo.uninstall_all_modules.lua"
for _, case in ipairs({ { "installing while logged in" },
  { "installing after a class change", classchange = true } }) do
  local how = case[1]
  local g = with_files({})
  local svo = g.svo
  g.w.run(readfile(UNINSTALL), "uninstall")
  g.w.env.gmcp.Char = { Name = { name = "Someone", fullname = "Someone" } }
  holding(g, 3, 100)
  if case.classchange then
    svo.classchange("Druid")
    eq(svo.me.class, "Druid", how .. ": this test's premise: the class changed")
    eq(kelp(g), "3 100", how .. ": this test's premise: the class change keeps the herbs in hand")
  end
  svo.uninstall_all_modules("sysUninstallPackage", "svof")
  check(how .. ": this test's premise: the uninstall stopped svof", not svo.systemloaded)
  g.w.env.svo_init_system()
  check(how .. ": this test's premise: svof started again", svo.systemloaded)
  eq(kelp(g), "0 100", how .. ": the hands are taken as empty")
end

if #failures == 0 then
  print(("ALL PASS (%d checks)"):format(checks))
else
  for _, f in ipairs(failures) do print("FAIL: " .. f) end
  print(("%d of %d checks failed"):format(#failures, checks))
  os.exit(1)
end
