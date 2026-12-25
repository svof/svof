-- Svof (c) 2011-2018 by Vadim Peretokin

-- Svof is licensed under a
-- Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International License.

-- You should have received a copy of the license along with this
-- work. If not, see <http://creativecommons.org/licenses/by-nc-sa/4.0/>.

svo = svo or {}; svo.loader = svo.loader or {}
svo.loader.misc = function()

local signals, sk, deepcopy, echos, echosd = svo.signals, svo.sk, svo.deepcopy, svo.echos, svo.echosd
local conf, affs, me, cp = svo.conf, svo.affs, svo.me, svo.cp

svo.vecho = function(newline, what)
  decho("<206,222,215>(<214,206,221>svof<206,222,215>)<252,251,254>: <249,244,254>" .. what)
  if newline then echo"\n" end
end

function svo.echos.Eleusis(newline, what)
  decho("<157,60,60>(<55,145,55>svof<157,60,60>)<212,245,112>: <62,245,62>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.Eleusis()
  return "<62,245,62>"
end

function svo.echos.LightGreen(newline, what)
  decho("<255,231,179>(<170,154,118>svof<255,231,179>)<255,241,210>: <255,219,140>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.LightGreen()
  return "<255,219,140>"
end

function svo.echos.Mhaldor(newline, what)
  decho("<157,60,60>(<255,0,0>svof<157,60,60>)<255,65,65>: <255,117,117>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.Mhaldor()
  return "<255,117,117>"
end

function svo.echos.Ashtan(newline, what)
  decho("<80,66,80>(<107,79,125>svof<80,66,80>)<87,85,89>: <159,128,180>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.Ashtan()
  return "<159,128,180>"
end

function svo.echos.Shallam(newline, what)
  decho("<32,128,94>(<53,213,157>svof<32,128,94>)<53,213,157>: <0,171,111>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.Shallam()
  return "<0,171,111>"
end

function svo.echos.Targossas(newline, what)
  decho("<32,128,94>(<53,213,157>svof<32,128,94>)<53,213,157>: <0,171,111>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.Targossas()
  return "<0,171,111>"
end

function svo.echos.Hashan(newline, what)
  decho("<206,222,215>(<170,175,175>svof<206,222,215>)<252,251,254>: <237,244,244>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.Hashan()
  return "<237,244,244>"
end

function svo.echos.Cyrene(newline, what)
  decho("<253,63,73>(<251,0,13>svof<253,63,73>): <253,114,121>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.Cyrene()
  return "<253,114,121>"
end

function svo.echos.default(newline, what)
  decho("<206,222,215>(<214,206,221>svof<206,222,215>)<252,251,254>: <249,244,254>" .. what)
  if newline then echo"\n" end
end

function svo.echosd.default()
  return "<249,244,254>"
end

function svo.updatevecho()
  svo.vecho = echos[conf.echotype] or echos[conf.org] or echos.default
  svo.getDefaultColor = echosd[conf.echotype] or echosd[conf.org] or echosd.default

  -- create an r,g,b table that we can setFgColor(unpack(getDefaultColorNums)) later
  svo.getDefaultColorNums = {
    ((echosd[conf.echotype] and echosd[conf.echotype]())
      or (echosd[conf.org] and echosd[conf.org]()) or
      echosd.default()
    ):match("<(%d+),(%d+),(%d+)>")}
end
signals.systemstart:connect(svo.updatevecho, "setup svo.getDefaultColorNums")
signals.orgchanged:connect(svo.updatevecho, "update svo.getDefaultColorNums")
if svo.systemloaded then svo.updatevecho() end

svo.test = 5

function svo.updateloggingconfig()
  if svo.conf.log == 'off' then
    svo.debugf = function() end
  elseif svo.conf.log == 'file' then
    svo.debugf = function(...)
      if not Logger then return end

      local args = {...}
      if #args < 2 and args[1] and args[1]:find("%", 1, true) then
        Logger:Log('svof', "not enough args to debugf: "..debug.traceback())
        return
      end
      Logger:Log('svof', string.format(...))
    end
  elseif svo.conf.log == 'echo' then
    svo.debugf = function(...)
      local args = {...}
      if #args < 2 and args[1] and args[1]:find("%", 1, true) then
        svo.echof("not enough args to debugf: "..debug.traceback())
        return
      end
      svo.echof(string.format(...))
    end
  else
    svo.debugf = function(...)
      if not Logger then return end

      local args = {...}
      if #args < 2 and args[1] and args[1]:find("%", 1, true) then
        Logger:Log('svof', "not enough args to debugf: "..debug.traceback())
        return
      end
      Logger:Log('svof', string.format(...))
    end
  end
end
svo.updateloggingconfig()

function svo.showprompt()
  if conf.singleprompt then svo.bottomprompt:clear() end

  -- https://bugs.launchpad.net/mudlet/+bug/982720 disallows (conf.singleprompt and 'svo.bottomprompt' or 'main')
  -- if conf.paused then
  --   if conf.singleprompt then
  --     decho('svo.bottomprompt', "<255,0,0>(<128,128,128>p<255,0,0>)<0,0,0> ")
  --   else
  --     decho("<255,0,0>(<128,128,128>p<255,0,0>)<0,0,0> ")
  --   end
  -- end

  if not conf.customprompt or affs.blackout or svo.innews then
    moveCursor('svo_prompt',0,getLastLineNumber('svo_prompt')-1)
    selectCurrentLine('svo_prompt')
    copy('svo_prompt')

    if conf.singleprompt then
      svo.bottomprompt:clear()

      if conf.paused then
        cecho('svo.bottomprompt', "<a_red>(<a_darkgrey>p<a_red>)<black> ")
      end
      appendBuffer('svo.bottomprompt')
    else
      if conf.paused then
        local currentline = getLineCount()
        deselect()
        moveCursor('main', 0, currentline)
        setFgColor(255, 0, 0)
        insertText("(")
        moveCursor('main', 1, currentline)
        setFgColor(128, 128, 128)
        insertText('p')
        moveCursor('main', 2, currentline)
        setFgColor(255, 0, 0)
        insertText(")")
        moveCursor('main', 3, currentline)
        setFgColor(0,0,0)
        insertText(" ")
        moveCursorEnd()
        resetFormat()
      end

      appendBuffer()
    end
  else
    if conf.singleprompt then
      cecho('svo.bottomprompt', cp.display() or "")
    else
      cecho(cp.display() or "")
    end
  end
end

local ofs = svo.ofs
ofs.origdecho = decho
function ofs.windowdecho(text)
  if sk.echofwindow == 'main' then -- workaround for https://github.com/vadi2/mudlet-lua/issues/1
    ofs.origdecho(text)
  else ofs.origdecho(sk.echofwindow, text) end
end

ofs.origecho = echo
function ofs.windowecho(text)
  if sk.echofwindow == 'main' then -- workaround for https://github.com/vadi2/mudlet-lua/issues/1
    ofs.origecho(text)
  else ofs.origecho(sk.echofwindow, text) end
end

function svo.echof(...)
  local t = {...}
  -- see if we want this to go to a window!
  local sfind = string.find
  if t[1] and t[2] and sfind(t[1], "^%w+$") and not sfind(t[1], "%", 1, true) then
    sk.echofwindow = t[1]
		
    moveCursorEnd(t[1])
    svo.vecho(true, string.format(select(2, ...)))
  else
    moveCursorEnd('main')
    local successful, s = pcall(string.format, ...)
    if successful then
      svo.vecho(true, s)
    else
      error(s, 2)
    end
  end
end

function svo.echofn(...)
  moveCursorEnd('main')
  svo.vecho(false, string.format(...) or "")
end

function svo.echon(...)
  echo(string.format(...))
end

function svo.itf(...)
  dinsertText(
    (
      (echosd[conf.echotype] and echosd[conf.echotype]()) or
      (echosd[conf.org] and echosd[conf.org]())or echosd.default()
    ) .. string.format(...) or "")
  -- debugf((echosd[conf.echotype] and echosd[conf.echotype]() or echosd.default()) .. string.format(...) or "")
end

function svo.errorf(...)
   error(string.format(...))
end

-- used in public API to allow $'s
function svo.snd(what, show)
  for _,w in ipairs(string.split(what, "%$")) do
    _G.send(w, show or false)
    if (affs.concussion or (conf.doubledo and affs.stupidity)) and not svo.sys.sync then
      _G.send(w, show or false)
    end
  end
end

-- given a table of keys and values as integers, return the key with highest value
function svo.getHighestKey(tbl)
  local result
  local highest
  for i,j in pairs(tbl) do
    if not highest or j > highest then
      highest = j
      result = i
    end
  end

  return result
end

function svo.getLowestKey(tbl)
  local result = select(1, next(tbl))
  local lowest = select(2, next(tbl))
  for i,j in pairs(tbl) do
    if j < lowest then
      lowest = j
      result = i
    end
  end

  return result
end

function svo.getHighestValue(tbl)
  local highest = 0
  for _,j in pairs(tbl) do
    if j > highest then
      highest = j
    end
  end

  return highest
end

function svo.getBoundary(tbl)
  local highest, lowest = 0, select(2, next(tbl))
  for _,j in pairs(tbl) do
    if j > highest then
      highest = j
    elseif j < lowest then
      lowest = j
    end
  end

  return highest, lowest
end

function svo.oneconcat(tbl)
  svo.assert(type(tbl) == 'table', "svo.oneconcat wants a table as an argument.")
  local result = {}
  for i,_ in pairs(tbl) do
    result[#result+1] = i
  end

  return table.concat(result, ", ")
end

function svo.oneconcatwithval(tbl)
  svo.assert(type(tbl) == 'table', "svo.oneconcatwithval wants a table as an argument.")
  local result = {}
  local sformat = string.format
  for i,v in pairs(tbl) do
    result[#result+1] = sformat("%s(%s)", i, v)
  end

  return table.concat(result, ", ")
end

function svo.concatand(t)
  svo.assert(type(t) == 'table', 'svo.concatand: argument must be a table')
  if #t == 0 then return ''
  elseif #t == 1 then return t[1]
  elseif #t == 2 then return t[1] .. " and " .. t[2]
  else
    return table.concat(t, ', ', 1, #t-1) .. ', and '..t[#t]
  end
end

function svo.concatandf(t, f)
  svo.assert(type(t) == 'table', "svo.concatandf: argument must be a table")

  return svo.concatand(svo.pl.tablex.map(f, t))
end

function svo.keystolist(t)
  local r = {}

  for k,_ in pairs(t) do
    r[#r+1] = k
  end

  return r
end

-- table -> number
-- given a shallow key-value table of items, returns the length of the biggest string value in it
function svo.longeststring(input)
  local longest, found = 0

  local type = type
  for _,v in pairs(input) do
    if type(v) == 'string' then
      found = true
      local length = #v

      if length > longest then longest = length end
    end
  end

  if found then return longest else return nil, "no strings found in the given table" end
end

function svo.safeconcat(t, separator)
  svo.assert(type(t) == 'table', "svo.safeconcat: argument must be a table")

  if #t == 0 then return ""
  elseif #t == 1 then return tostring(t[1])
  else
    local temp = {}
    for i = 1, #t do
      temp[#temp+1] = tostring(t[i])
    end
    return table.concat(temp, separator or '')
  end
end

function svo.deleteLineP()
  deleteLine()
  svo.gagline = true -- used for not echoing things on lines that'll be deleted
  svo.sk.onprompt_beforeaction_add('deleteLine', function()
    svo.gagline = false
  end)

  -- if not on shipmode, or in shipmode but didn't actually see the ship prompt...
  if not conf.shipmode or not svo.me.shippromptn then
    tempLineTrigger(1,1,[[
      if isPrompt() then
        deleteLine()
      end
    ]])
  else
    -- remember when the deletion was requested, to work out if we should delete the prompt or not
    sk.requested_deletelineP = getLineCount()
    sk.onprompt_beforeaction_add("deleteLineP shipmode", function()
      if svo.conf.shipmode and svo.me.shippromptn and sk.requested_deletelineP+1 == svo.me.shippromptn then
        local from, to = svo.me.shippromptn , getLineCount()
        for i = from, to-1 do
          moveCursor(0, i) deleteLine()
        end
        moveCursorEnd()
         -- wrapLine(to) deleteLine()
        tempLineTrigger(0, 1, [[deleteLine()]]) -- cover the customprompt over after
      end
    end)
  end
end

function svo.deleteAllP(count)
  if not count then deleteLine() end
  tempLineTrigger(count or 1,1,[[
  deleteLine()
  if not isPrompt() then
    svo.deleteAllP()
  end
]])
end

function svo.containsbyname(t, value)
  svo.assert(type(t) == 'table', "svo.containsbyname wants a table!")
  for k, v in pairs(t) do
    if v == value then return k end
  end

  return false
end

function svo.contains(t, value)
  svo.assert(type(t) == 'table', "svo.contains wants a table!")
  for k, v in pairs(t) do
    if v == value then
      return true
    elseif k == value then
      return true
    elseif type(v) == 'table' then
      if svo.contains(v, value) then return true end
    end
  end

  return false
end

-- longer priorities take the first order
function svo.syncdelay()
  if not svo.sys.sync then
    return 0
  elseif affs.aeon or affs.retardation then
    return 1
  else return 0 -- failsafe
  end
end

function svo.events(event, ...)
  local name = event:lower()
  if signals[name] then signals[name]:emit(...) end
end

function svo.gevents(_, key)
  local name = key:gsub("%.",""):lower()
  if signals[name] then signals[name]:emit() end
end

local yes = {'yes', 'yep', 'yup', 'oui', 'on', 'y', 'da', 'yeah', 'ja'}
local no = {'no', 'nope', 'non', 'off', 'n', 'net', 'nein', 'nah'}
function svo.convert_string(which)
  if type(which) == 'string' then which = which:lower() end
  if svo.contains(yes, which) or which == true then return true end
  if svo.contains(no, which) or which == false then return false end
  return nil
end
svo.toboolean = svo.convert_string

function svo.convert_boolean(which)
  if which == true then return 'on'
  else return 'off' end
end

-- The lines of the paragraph so far, as the game sent them. Mudlet's buffer
-- isn't: svof's own warnings and other echoes are added to its lines, and
-- a line longer than the profile's "Wrap lines at" is cut into several, so
-- an exact search of getLines() missed lines that were there. The Prompt
-- trigger's condition calls this for every line that isn't a prompt, before
-- that line is wrapped, and svo.onprompt clears the list. Each entry keeps
-- the buffer line it arrived on, to leave out the line being processed.
function svo.note_paragraph_line()
  local t = svo.paragraph_lines
  t[#t+1] = { n = getLastLineNumber('main'), text = line }
end

-- Whether entry, a saved line, is the line being processed: the last line in
-- the buffer, which the Prompt trigger has saved already if it ran before the
-- trigger asking. Its buffer line alone can't say: deleteLine(), as a gag
-- uses, renumbers the buffer, so the line after a gagged one arrives on the
-- gagged one's number
local function is_current(entry)
  return entry ~= nil and entry.n == getLastLineNumber('main') and entry.text == line
end

-- The paragraph's lines before the one being processed, as getLines() up to
-- it gave: a trigger doesn't find its own line, and the prompt finds every
-- line, a gagged one included
function svo.paragraph_so_far()
  local lines = svo.paragraph_lines
  local n = #lines
  if is_current(lines[n]) then n = n - 1 end
  local t = {}
  for i = 1, n do t[i] = lines[i].text end
  return t
end
local paragraph_so_far = svo.paragraph_so_far

-- Forgets the saved lines before the one being processed, for a trigger that
-- deletes them and feeds them through the triggers again, which saves each
-- one anew. Call it before deleting them
function svo.forget_paragraph_so_far()
  local lines = svo.paragraph_lines
  local own = lines[#lines]
  svo.paragraph_lines = is_current(own) and { own } or {}
end

-- the game's line before the one being processed, or "" for the paragraph's
-- first, where getLines() gave the prompt
function svo.previous_paragraph_line()
  local t = paragraph_so_far()
  return t[#t] or ""
end

function svo.find_until_last_paragraph (pattern, type)
  local t = paragraph_so_far()

  local find = string.find
  for i = 1, #t do
    local line = t[i]

    if type == 'exact' and line == pattern then return true
    elseif type == 'pattern' and find(line, pattern) then return true
    elseif type == 'substring' and find(line, pattern, 1, true) then return true end
  end

  return false
end

-- returns the count of matches from the current line until the start of the paragraph
function svo.count_until_last_paragraph (pattern, type)
  local t = paragraph_so_far()

  local find, count = string.find, 0
  for i = 1, #t do
    local line = t[i]

    if type == 'exact' and line == pattern then count = count + 1
    elseif type == 'pattern' and find(line, pattern) then count = count + 1
    elseif type == 'substring' and find(line, pattern, 1, true) then count = count + 1 end
  end

  return count
end

-- Reads a Lua file that returns a table, such as the catalogs in Svof's
-- folder, in an environment of its own so it can't reach svof: the table,
-- false when there's no file, or nil and why it couldn't be read. name is
-- the chunk's name in an error
function svo.read_data_file(path, name)
  local f = io.open(path, "r")
  if not f then return false end
  local text = f:read("*a")
  f:close()
  local chunk, err
  if setfenv then
    chunk, err = loadstring(text, "=" .. name)
    if chunk then setfenv(chunk, {}) end
  else
    chunk, err = load(text, "=" .. name, "t", {})
  end
  local ok, t = false, err
  if chunk then ok, t = pcall(chunk) end
  if ok and type(t) == 'table' then return t end
  return nil, ok and "it doesn't return a table" or tostring(t)
end

-- merge table2 into table1
svo.update = function (t1, t2)
  for k,v in pairs(t2) do
    if type(v) == 'table' then
      t1[k] = svo.update(t1[k] or {}, v)
    else
      t1[k] = v
    end
  end
  return t1
end

-- assumes two table are of same length and does not recurse
-- Returns the value-key list of differences as the values are in t2, each value once
svo.basictableindexdiff = function (t1, t2)
  local diff, listed = {}, {}
  -- have to use pairs to cover holes
  -- a value that moved differs in both tables; list it once
  for k,v in pairs(t1) do
    if v ~= t2[k] and not listed[v] then diff[#diff+1] = v; listed[v] = true end
  end
  for k,v in pairs(t2) do
    if v ~= t1[k] and not listed[v] then diff[#diff+1] = v; listed[v] = true end
  end

  return diff
end

svo.oldsend = _G.send
local fancy_send_commands = {}

function svo.fancysend(what, store)
  if conf.batch then svo.sendc(what); sk.systemscommands[what] = true else svo.oldsend(what, false) end

  if (affs.concussion or (conf.doubledo and affs.stupidity)) and not svo.sys.sync and
    not svo.sys.sendonceonly then
    if conf.batch then svo.sendc(what); sk.systemscommands[what] = true else svo.oldsend(what, false) end
  end

  if conf.repeatcmd > 0 then
    for _ = 1, conf.repeatcmd do
      if conf.batch then svo.sendc(what); sk.systemscommands[what] = true else svo.oldsend(what, false) end
    end
  end

  if not store then return end

  fancy_send_commands[#fancy_send_commands+1] = what
end

function svo.fancysendall()
  if #fancy_send_commands == 0 then return end

  if conf.commandechotype == 'fancynewline' then echo'\n' end
  decho(string.format("<51,0,255>(<242,234,233>%s<51,0,255>)",
    table.concat(fancy_send_commands, "<102,98,97>|<242,234,233>"))
  )
  fancy_send_commands = {}
end

function svo.yep ()
  return "<0,250,0>Yep" .. svo.getDefaultColor()
end

function svo.nope ()
  return "<250,0,0>Nope" .. svo.getDefaultColor()
end

function svo.red (what)
  return "<250,0,0>" .. what .. svo.getDefaultColor()
end

function svo.green (what)
  return "<0,250,0>" .. what .. svo.getDefaultColor()
end

function svo.sk.reverse(a)
  return (a:gsub("().", function (p)
    return a:sub(#a-p+1,#a-p+1);
  end))
end

function svo.sk.anytoshort(exit)
  local t = {
    n = 'north',
    e = 'east',
    s = 'south',
    w = 'west',
    ne = 'northeast',
    se = 'southeast',
    sw = 'southwest',
    nw = 'northwest',
    u = 'up',
    d = 'down',
    ['in'] = 'in',
    out = 'out'
  }
  local rt = {}
  for s,l in pairs(t) do
    rt[l] = s; rt[s] = s
  end

  return rt[exit]
end

-- rewielding
--[[
basis:
  we re-wield items only we know we had wielded, that we unwielded involuntarily

  received items.update - if it doesn't have an 'l' or an 'r' attribute, then it means we unwielded it, or picked it up,
  or whatever. So, check if we had it wielded - if we did, then this was unwielded. needs rewielding.

  received items.updateif it does have an 'l' or an 'r' attribute, remember this as wielded - save in
  svo.me.wielding_left or svo.me.wielding_right.
]]

signals.gmcpcharname:connect(function ()
  sendGMCP("Char.Items.Inv")
  send("\n")
end, "check gmcp inv on login")

signals.gmcpcharitemslist:connect(function()
  -- catch what is wielded
  local t = gmcp.Char.Items.List
  if t.location ~= 'inv' then return end

  me.wielded = {}

  for _, item in pairs(t.items) do
    if item.id and item.attrib then
      local lefthand, righthand = string.find(item.attrib, 'l', 1, true), string.find(item.attrib, 'L', 1, true)

      if (lefthand or righthand) then
        me.wielded[item.id] = deepcopy(item)

        if lefthand and righthand then
          me.wielded[item.id].hand = 'both'
        elseif lefthand then
          me.wielded[item.id].hand = 'left'
        else
          me.wielded[item.id].hand = 'right'
        end
      end
    end
  end

  raiseEvent("svo me.wielded updated")
end, "update svo.me.wielded")

function svo.ceased_wielding(what)
  for itemid, item in pairs(me.wielded) do
    if item.name and item.name == what then
      me.wielded[itemid] = nil
      raiseEvent("svo me.wielded updated")
      return
    end
  end
end

function svo.unwielded(itemid, name)
  sk.rewielddables = sk.rewielddables or {}
  if not (sk.rewielddables[1] and sk.rewielddables[1].id == itemid) then
    sk.rewielddables[#sk.rewielddables+1] = {id = itemid, name = name}
  end

  if conf.autorewield then
    signals.before_prompt_processing:connect(sk.checkrewield, "run checkrewield")
  end

  me.wielded[itemid] = nil
  raiseEvent("svo me.wielded updated")
end

signals.gmcpcharitemsupdate:connect(
function ()
  local t = gmcp.Char.Items.Update

  if t.location ~= 'inv' or type(me.wielded) ~= 'table' then return end

  -- unwielded?
  if t.item.id and me.wielded[t.item.id] and t.item.name and
    (not t.item.attrib or (not string.find(t.item.attrib, 'l', 1, true) and
      not string.find(t.item.attrib, 'L', 1, true))) then
    svo.unwielded(t.item.id, t.item.name)

  -- wielded? allow for a re-update on the wielding data as well
  elseif t.item.attrib and t.item.id and (string.find(t.item.attrib, 'l', 1, true) or
    string.find(t.item.attrib, 'L', 1, true)) then
    local lefthand, righthand = string.find(t.item.attrib, 'l', 1, true), string.find(t.item.attrib, 'L', 1, true)

    me.wielded[t.item.id] = deepcopy(t.item)

    if lefthand and righthand then
      me.wielded[t.item.id].hand = 'both'
    elseif lefthand then
      me.wielded[t.item.id].hand = 'left'
    else
      me.wielded[t.item.id].hand = 'right'
    end

    svo.checkaction(svo.dict.rewield.physical)
    if svo.actions.rewield_physical then
      svo.lifevision.add(svo.actions.rewield_physical.p, nil, t.item.id)
    end
    raiseEvent("svo me.wielded updated")
  end
end, "update svo.me.wielded off gmcp update")

signals.gmcpcharitemsremove:connect(function ()
  local t = gmcp.Char.Items.Remove
  if t.location ~= 'inv' or type(me.wielded) ~= 'table' then return end
  local itemid = tostring(t.item.id)
  if me.wielded[itemid] then
    svo.unwielded(itemid, me.wielded[itemid].name or "")
  end
end, "update svo.me.wielded off gmcp remove")

function svo.setdefaultprompt()
  if svo.haveskillset('shindo') then
    svo.config.set('customprompt',
      [[^1@healthh, ^2@manam, ^5@endurancee, ^4@willpowerw @promptstringorig@affs^6@shin^w-]], false)
  elseif svo.haveskillset('kaido') then
    svo.config.set('customprompt',
      [[^1@healthh, ^2@manam, ^5@endurancee, ^4@willpowerw @promptstringorig@affs^6@kai^W-]], false)
  else
    svo.config.set('customprompt',
      [[^1@healthh, ^2@manam, ^5@endurancee, ^4@willpowerw @promptstringorig@affs^W-]], false)
  end
end

signals.enablegmcp:connect(function()
  sendGMCP([[Core.Supports.Add ["IRE.Time 1"] ]])
  sendGMCP("IRE.Time.Request")
end, "enable and check time")

function svo.setignore(k,v)
  -- default to true, use unsetignore to clear
  if v == nil then v = true end

  svo.ignore[k] = v
  raiseEvent("svo ignore changed", k)
end

function svo.unsetignore(k)
  svo.ignore[k] = nil
  raiseEvent("svo ignore changed", k)
end

function svo.setserverignore(k)
  svo.serverignore[k] = true
  raiseEvent("svo serverignore changed", k)
end

function svo.unsetserverignore(k)
  svo.serverignore[k] = nil
  if svo.sk.added_to_serverside[k] then svo.serverignore[k] = false end
  raiseEvent("svo serverignore changed", k)
end

-- returns the folder Svof is installed in
-- As a package, Mudlet unpacks resources into <profile home>/svof/, which is
-- where the system's own files live. Previously this was derived from the
-- bootstrap module's xml path, which no longer exists.
function svo.installationfolder()
  return getMudletHomeDir() .. "/svof"
end

end -- end of svo misc loader

if svo.systemloaded then svo.loader.misc() end