--[[
Logic-level test of svof's use of the game's CURING REJECTION for lust.

The game's serverside curing rejects every lust it sees except from names
on its whitelist, keeps its switch across logins (whether its whitelist and
assumed list survive one isn't known), and only sees a lust when you aren't
blacked out (Announce #5524).
That's svof's whitelist mode (vconfig autoreject white), with the lust list
as the whitelist. With serverside on, svof now:

- turns the game's rejection on when serverside has lust (vshow server) in
  whitelist mode, and off otherwise: in blacklist mode, with autoreject
  off, or with svof handling lust;
- reads the game's whitelist once a login with WHITELIST SHOW, then adds
  and removes names until it matches the lust list, before turning
  rejection on, as the game asks. Add replies are matched by name; a
  whitelist it can't read, or that never comes, is reported and left
  unread, not taken for an empty one;
- keeps rejecting itself until the game answers svof's own ON, and again
  once the game says it's off, a player's own CURING REJECTION OFF
  included, without sending ON against it. An ON reply svof didn't ask
  for, which can be an illusion, hands nothing over;
- keeps rejecting itself in blacklist mode, which the game can't do;
- takes a lust off when the game's REJECT gets the reply, which svof
  ignored with anti-illusion on, since svof hadn't sent the REJECT, but
  only when the [Curing]: line named the one the reply names;
- tells the game with ASSUME about a lust it sees in blackout;
- turns the game's rejection off when serverside goes off.

This runs the real loaders through tools/svof_world.lua for a Magi and
feeds the game's replies as lines. The replies are the ones captured in
game on 2026-11-13, a whitelist of several names included ("A, B, and
C."). It proves what svof sends and how it reads the replies, not what
the game does with the commands.

Run: lua tools/test_lust_rejection.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function check(desc, ok, detail)
  checks = checks + 1
  if not ok then failures[#failures + 1] = desc .. (detail and (": " .. detail) or "") end
end

-- long enough for svof's sends to go out, and short of the 10 seconds it
-- listens for the game's replies after its last command
local function settle(w)
  for _ = 1, 4 do w.advance(1) end
end

-- svof's sends, as single commands: it batches some into its serverside
-- aliases, "setalias multicmd a/b" and "9multicmd {a}{b}"
local function commands(w, from)
  local out = {}
  for i = from or 1, #w.sent do
    local s = w.sent[i]
    local batch = s:match("^setalias multicmd (.*)$")
    if batch then
      for c in batch:gmatch("[^/]+") do out[#out + 1] = c end
    elseif s:match("^9multicmd ") then
      for c in s:gmatch("{([^}]*)}") do out[#out + 1] = c end
    else
      out[#out + 1] = s
    end
  end
  return out
end

-- the CURING REJECTION commands among them, without the prefix
local function rejections(w, from)
  local out = {}
  for _, c in ipairs(commands(w, from)) do
    local r = c:match("^curing rejection (.*)$")
    if r then out[#out + 1] = r end
  end
  return out
end

local function same(got, want)
  if #got ~= #want then return false end
  for i = 1, #want do if got[i] ~= want[i] then return false end end
  return true
end

local function show(t) return "{" .. table.concat(t, " | ") .. "}" end

-- a Magi with this lust list, with svof's own events dispatched to its signals
local function magi(lustlist)
  local w = world.new({ class = "Magi" })
  local recorded = w.env.raiseEvent
  w.env.raiseEvent = function(name, ...)
    recorded(name, ...)
    w.svo.events(name, ...)
  end
  for _, name in ipairs(lustlist or {}) do w.svo.me.lustlist[name] = true end
  return w
end

-- and on serverside
local function serverside_on(lustlist)
  local w = magi(lustlist)
  w.svo.conf.serverside = true
  w.svo.signals["svo config changed"]:emit("serverside")
  settle(w)
  return w
end

local NOBODY = "You have no people that you will not automatically reject the lust of."
local ON_NOW = "You will now automatically reject the lust of your enemies."
local ON_ALREADY = "You are already automatically rejecting the lust of your enemies."
local OFF_NOW = "You will no longer automatically reject the lust of your enemies."
local OFF_ALREADY = "You're already not rejecting the lust of your enemies."

-- the echoes since the given count, as one string
local function said_since(w, from)
  return table.concat(w.echoes, "", from + 1)
end

-- on serverside with lust handed to it, the whitelist read and the game's
-- rejection confirmed on
local function handed_over(lustlist)
  local w = serverside_on(lustlist)
  w.svo.setserverignore("lovers")
  settle(w)
  w.line(NOBODY)
  settle(w)
  w.line(ON_NOW)
  return w
end

-- ===== svof has lust: the game's rejection goes off =====

do
  local w = serverside_on({ "Alex" })
  check("svof has lust by default", w.svo.serverignore.lovers == false, tostring(w.svo.serverignore.lovers))
  check("serverrejects is false", w.svo.serverrejects() == false)
  check("turning serverside on sends rejection off, and nothing else",
    same(rejections(w), { "off" }), show(rejections(w)))
end

-- ===== serverside has lust: whitelist first, then on =====

do
  local w = serverside_on({ "Alex", "Dana" })
  local from = #w.sent + 1
  w.svo.setserverignore("lovers")
  settle(w)
  check("handing lust to serverside asks for the whitelist first",
    same(rejections(w, from), { "whitelist show" }), show(rejections(w, from)))

  from = #w.sent + 1
  check("the empty whitelist reply is read", w.line(NOBODY) == 1)
  settle(w)
  check("it then adds the lust list and turns rejection on, in that order",
    same(rejections(w, from), { "whitelist add Alex", "whitelist add Dana", "on" }), show(rejections(w, from)))
  check("serverrejects waits for the game to say it's on", w.svo.serverrejects() == false)

  for _, l in ipairs({ "You add Alex to your rejection whitelist.", "You add Dana to your rejection whitelist.",
    ON_NOW }) do
    check("reply is caught: " .. l, w.line(l) == 1)
  end
  check("serverrejects is true once the game says so", w.svo.serverrejects() == true)

  -- a lust list change sends only the difference
  from = #w.sent + 1
  w.svo.me.lustlist.Dana = nil
  w.svo.me.lustlist.Quinn = true
  w.svo.signals["svo config changed"]:emit("lustlist")
  settle(w)
  check("a lust list change adds and removes only the differences",
    same(rejections(w, from), { "whitelist add Quinn", "whitelist remove Dana" }), show(rejections(w, from)))

  -- the game refuses a name it doesn't know
  local echoes = #w.echoes
  check("the refusal is caught", w.line("Add who to your rejection whitelist?") == 1)
  local said = table.concat(w.echoes, "", echoes + 1)
  check("a refused name is reported", said:find("doesn't know Quinn", 1, true) ~= nil, said)
  check("a refused name is dropped from svof's copy of the whitelist", w.svo.sk.rejection.whitelist and
    w.svo.sk.rejection.whitelist.quinn == nil)

  -- listening stops a while after the last command; the switch's replies
  -- are always heard
  for _ = 1, 15 do w.advance(1) end
  check("the replies aren't caught later", w.line("You add Alex to your rejection whitelist.") == 0)
  check("the switch's replies are", w.line(ON_ALREADY) == 1)

  -- nothing changed: nothing is sent
  from = #w.sent + 1
  w.svo.signals["svo config changed"]:emit("lustlist")
  settle(w)
  check("a sync with nothing to change sends nothing", #rejections(w, from) == 0, show(rejections(w, from)))

  -- blacklist mode: the game can't, so off, and svof rejects
  from = #w.sent + 1
  w.svo.conf.autoreject = "black"
  w.svo.signals["svo config changed"]:emit("autoreject")
  settle(w)
  check("blacklist mode turns rejection off", same(rejections(w, from), { "off" }), show(rejections(w, from)))
  check("in blacklist mode svof rejects itself", w.svo.dict.lovers.physical.servercannot() == true)
  local echoes = #w.echoes
  w.line(OFF_NOW)
  check("svof's own OFF isn't reported as the player's", said_since(w, echoes) == "", said_since(w, echoes))

  -- back to whitelist mode
  from = #w.sent + 1
  w.svo.conf.autoreject = "white"
  w.svo.signals["svo config changed"]:emit("autoreject")
  settle(w)
  check("whitelist mode turns it on again", same(rejections(w, from), { "on" }), show(rejections(w, from)))
  check("svof rejects itself until the game turns it on", w.svo.dict.lovers.physical.servercannot() == true)
  w.line(ON_NOW)
  check("in whitelist mode svof leaves it to serverside", w.svo.dict.lovers.physical.servercannot() == false)

  -- autoreject off ignores lust
  from = #w.sent + 1
  w.svo.ignore.lovers = true
  w.svo.signals["svo config changed"]:emit("autoreject")
  settle(w)
  check("autoreject off turns rejection off", same(rejections(w, from), { "off" }), show(rejections(w, from)))
  w.svo.ignore.lovers = nil

  -- a new login reads the whitelist again
  w.svo.signals["svo config changed"]:emit("autoreject")
  settle(w)
  from = #w.sent + 1
  w.svo.setupserverside()
  settle(w)
  local got = rejections(w, from)
  check("a login reads the whitelist again", got[#got] == "whitelist show", show(got))
  from = #w.sent + 1
  w.line("You will not automatically reject the lust of: Alex and Quinn.")
  settle(w)
  check("a login sets the switch once the whitelist is read",
    same(rejections(w, from), { "on" }), show(rejections(w, from)))
end

-- ===== serverside switched on: each command once =====

-- the way a player turns it on (vconfig serverside on, tn serverside): the
-- tntf's on() runs svo.setupserverside first, then "svo config changed" is
-- raised, so the setup's delayed sync and the config handler's both run
local function switch_serverside_on(lustlist, lust_to_serverside)
  local w = magi(lustlist)
  if lust_to_serverside then w.svo.serverignore.lovers = true end
  w.svo.tntf_set("serverside", "on", false)
  for _ = 1, 8 do w.advance(1) end
  return w
end

do
  local w = switch_serverside_on({ "Alex" })
  check("serverside on, svof handling lust: exactly one rejection off",
    same(rejections(w), { "off" }), show(rejections(w)))
end

do
  local w = switch_serverside_on({ "Alex", "Dana" }, true)
  check("serverside on with lust on serverside: one whitelist show",
    same(rejections(w), { "whitelist show" }), show(rejections(w)))
  local from = #w.sent + 1
  w.line(NOBODY)
  for _ = 1, 8 do w.advance(1) end
  check("and after the reply, the adds and one on",
    same(rejections(w, from), { "whitelist add Alex", "whitelist add Dana", "on" }), show(rejections(w, from)))
end

-- ===== a login with serverside already on =====

do
  local w = world.new({ class = "Magi" })
  w.svo.conf.serverside = true
  w.svo.me.lustlist.Alex = true
  w.svo.setupserverside()
  for _ = 1, 8 do w.advance(1) end
  check("a login with serverside already on sets the switch off, once",
    same(rejections(w), { "off" }), show(rejections(w)))
end

do
  local w = world.new({ class = "Magi" })
  w.svo.conf.serverside = true
  w.svo.me.lustlist.Alex = true
  w.svo.serverignore.lovers = true
  w.svo.setupserverside()
  for _ = 1, 8 do w.advance(1) end
  check("a login with serverside already on reads the whitelist",
    same(rejections(w), { "whitelist show" }), show(rejections(w)))
  local from = #w.sent + 1
  w.line(NOBODY)
  for _ = 1, 8 do w.advance(1) end
  check("and then sets the switch",
    same(rejections(w, from), { "whitelist add Alex", "on" }), show(rejections(w, from)))
end

-- ===== reading a whitelist with names =====

-- the game's form, with a serial comma, and the same without one
for _, form in ipairs({ "Alex, Quinn, and Sam", "Alex, Quinn and Sam" }) do
  local w = serverside_on({ "Alex", "Dana" })
  w.svo.setserverignore("lovers")
  settle(w)
  local from = #w.sent + 1
  w.line("You will not automatically reject the lust of: " .. form .. ".")
  settle(w)
  check("whitelist '" .. form .. "': adds what's missing, removes what isn't on the lust list",
    same(rejections(w, from), { "whitelist add Dana", "whitelist remove Quinn", "whitelist remove Sam", "on" }),
    show(rejections(w, from)))
end

-- ===== the curing loop: serverside rejects, unless it can't =====

local function lusted(w, name)
  w.svo.valid.simplelovers(name)
  w.prompt()
end

local function svof_picks(w)
  local p = w.svo.check_balanceful_acts(true)
  return p and p.action_name or "nothing"
end

do
  local w = serverside_on({})
  w.svo.setserverignore("lovers")
  settle(w)
  w.line(NOBODY)
  settle(w)
  w.line(ON_NOW)
  lusted(w, "Alex")
  check("a lust is tracked", w.svo.affs.lovers ~= nil and w.svo.dict.lovers.map.Alex == true)
  check("svof leaves the REJECT to serverside in whitelist mode", svof_picks(w) ~= "lovers", svof_picks(w))
  w.svo.conf.autoreject = "black"
  w.svo.me.lustlist.Alex = true
  check("svof sends the REJECT itself in blacklist mode", svof_picks(w) == "lovers", svof_picks(w))
end

-- ===== serverside's REJECT takes the lust off =====

local function server_rejects(w, name, reply)
  w.svo.curingcommand("REJECT " .. name:upper())
  if reply == "friendship" then
    w.env.multimatches = { { "You reject the friendship of" }, { "You reject the friendship of " .. name .. ".", name } }
    w.svo.valid.cured_lovers()
  else
    w.env.matches = { "Why would you reject " .. name .. "?", name }
    w.svo.valid.cured_lovers_nobody()
  end
  w.prompt()
end

do
  local w = serverside_on({})
  w.svo.setserverignore("lovers")
  settle(w)
  w.svo.conf.aillusion = true
  lusted(w, "Alex")
  lusted(w, "Dana")
  server_rejects(w, "Alex", "friendship")
  check("serverside's REJECT takes that name off", w.svo.dict.lovers.map.Alex == nil)
  check("and leaves the other", w.svo.dict.lovers.map.Dana == true and w.svo.affs.lovers ~= nil)
  server_rejects(w, "Dana", "nobody")
  check("a failed serverside REJECT takes that name off too", w.svo.dict.lovers.map.Dana == nil)
  check("with nobody left, lust is gone", w.svo.affs.lovers == nil)

  -- the reply without a serverside REJECT is still refused with anti-illusion on
  lusted(w, "Alex")
  w.env.multimatches = { { "You reject the friendship of" }, { "You reject the friendship of Alex.", "Alex" } }
  w.svo.valid.cured_lovers()
  w.prompt()
  check("the reply alone, with anti-illusion on, changes nothing", w.svo.dict.lovers.map.Alex == true)
end

-- ===== a lust seen in blackout is passed on =====

do
  local w = serverside_on({})
  w.svo.setserverignore("lovers")
  settle(w)
  w.line(NOBODY)
  settle(w)
  w.line(ON_NOW)
  local from = #w.sent + 1
  lusted(w, "Alex")
  settle(w)
  check("outside blackout, serverside sees it itself", #rejections(w, from) == 0, show(rejections(w, from)))
  w.svo.addaffdict(w.svo.dict.blackout)
  from = #w.sent + 1
  lusted(w, "Dana")
  settle(w)
  check("in blackout, svof tells serverside", same(rejections(w, from), { "assume Dana" }), show(rejections(w, from)))
end

do
  local w = serverside_on({})
  w.svo.addaffdict(w.svo.dict.blackout)
  local from = #w.sent + 1
  lusted(w, "Dana")
  settle(w)
  check("in blackout, with svof handling lust, nothing is assumed", #rejections(w, from) == 0, show(rejections(w, from)))
end

-- ===== svof rejects itself until the game confirms =====

do
  local w = serverside_on({ "Alex" })
  w.svo.setserverignore("lovers")
  settle(w)
  check("with the whitelist unread, svof keeps rejecting itself", w.svo.dict.lovers.physical.servercannot() == true)
  w.line(NOBODY)
  settle(w)
  check("with ON sent and not answered, svof keeps rejecting itself",
    w.svo.dict.lovers.physical.servercannot() == true)
  w.line(ON_ALREADY)
  check("the game's 'already' answer confirms it too", w.svo.dict.lovers.physical.servercannot() == false)
end

do
  local w = serverside_on({ "Alex" })
  w.svo.setserverignore("lovers")
  settle(w)
  local echoes = #w.echoes
  for _ = 1, 12 do w.advance(1) end
  local said = said_since(w, echoes)
  check("a whitelist that never came is reported", said:find("didn't answer", 1, true) ~= nil, said)
  check("and svof goes on rejecting itself", w.svo.dict.lovers.physical.servercannot() == true)
end

-- ===== a player's own CURING REJECTION OFF and ON =====

do
  local w = handed_over({ "Alex" })
  for _ = 1, 15 do w.advance(1) end
  local echoes, from = #w.echoes, #w.sent + 1
  check("a hand-typed OFF is heard after svof's listening", w.line(OFF_NOW) == 1)
  check("svof rejects lust itself again", w.svo.dict.lovers.physical.servercannot() == true)
  local said = said_since(w, echoes)
  check("and says so", said:find("rejecting lust itself", 1, true) ~= nil, said)
  settle(w)
  check("without sending ON against the player", #rejections(w, from) == 0, show(rejections(w, from)))
  -- an ON reply can be illusioned, and svof didn't ask for this one
  w.line(ON_NOW)
  check("an ON svof didn't ask for doesn't hand lust over", w.svo.serverrejects() == false)
  check("so svof goes on rejecting itself", w.svo.dict.lovers.physical.servercannot() == true)
end

do
  local w = handed_over({ "Alex" })
  w.line(OFF_ALREADY)
  check("the 'already not' reply also hands rejecting back to svof", w.svo.dict.lovers.physical.servercannot() == true)
end

do
  -- the whitelist never read, so svof never sent ON
  local w = serverside_on({ "Alex" })
  w.svo.setserverignore("lovers")
  settle(w)
  w.line(ON_NOW)
  check("with ON never sent, an ON reply doesn't hand lust over", w.svo.serverrejects() == false)
end

do
  -- svof's ON answered once; a second ON after the window isn't svof's
  local w = handed_over({ "Alex" })
  for _ = 1, 15 do w.advance(1) end
  w.line(OFF_NOW)
  w.line(ON_ALREADY)
  check("after the window, an ON reply doesn't hand lust over again", w.svo.serverrejects() == false)
end

-- ===== the reply counts as serverside's only for the name it rejected =====

local function illusioned_reply(w, name, kind)
  if kind == "friendship" then
    w.env.multimatches = { { "You reject the friendship of" }, { "You reject the friendship of " .. name .. ".", name } }
    w.svo.valid.cured_lovers()
  else
    w.env.matches = { "Why would you reject " .. name .. "?", name }
    w.svo.valid.cured_lovers_nobody()
  end
  w.prompt()
end

do
  local w = serverside_on({})
  w.svo.setserverignore("lovers")
  settle(w)
  w.svo.conf.aillusion = true
  lusted(w, "Alex")
  w.svo.curingcommand("EAT KELP")
  illusioned_reply(w, "Alex", "friendship")
  check("an unrelated [Curing]: line doesn't pass an illusioned reply", w.svo.dict.lovers.map.Alex == true)
  w.svo.curingcommand("EAT KELP")
  illusioned_reply(w, "Alex", "nobody")
  check("nor an illusioned 'Why would you reject'", w.svo.dict.lovers.map.Alex == true)
  w.svo.curingcommand("REJECT DANA")
  illusioned_reply(w, "Alex", "friendship")
  check("nor a REJECT of someone else", w.svo.dict.lovers.map.Alex == true)
  w.svo.curingcommand("REJECT ALEX")
  illusioned_reply(w, "Alex", "friendship")
  check("a REJECT of that name does", w.svo.dict.lovers.map.Alex == nil)
end

-- ===== a whitelist reply svof can't read isn't an empty whitelist =====

do
  local w = serverside_on({ "Alex" })
  w.svo.setserverignore("lovers")
  settle(w)
  local echoes, from = #w.echoes, #w.sent + 1
  -- cut where the game might wrap it
  w.line("You will not automatically reject the lust of: Alex, Quinn, Sam,")
  w.line("and Dana.")
  settle(w)
  check("a wrapped whitelist reply is left unread", w.svo.sk.rejection.whitelist == nil)
  check("and nothing is sent for it", #rejections(w, from) == 0, show(rejections(w, from)))
  check("svof keeps rejecting itself", w.svo.dict.lovers.physical.servercannot() == true)
  for _ = 1, 12 do w.advance(1) end
  local said = said_since(w, echoes)
  local _, count = said:gsub("rejection whitelist", "")
  check("it's reported once", count == 1, said)
  check("and isn't also reported as unanswered", said:find("didn't answer", 1, true) == nil, said)
end

-- ===== the window for svof's ON closes =====

do
  local w = serverside_on({ "Alex" })
  w.svo.setserverignore("lovers")
  settle(w)
  w.line(NOBODY)
  settle(w)
  -- svof sent ON and its reply never came
  for _ = 1, 15 do w.advance(1) end
  w.line(ON_NOW)
  check("an ON reply after the window isn't taken for the answer to svof's", w.svo.serverrejects() == false)
end

-- ===== add replies are matched by name =====

do
  local w = serverside_on({})
  w.svo.setserverignore("lovers")
  settle(w)
  w.line(NOBODY)
  settle(w)
  w.svo.me.lustlist.Alex, w.svo.me.lustlist.Quinn = true, true
  w.svo.signals["svo config changed"]:emit("lustlist")
  settle(w)
  local echoes = #w.echoes
  -- the reply to the player's own add first, then the game's refusal of
  -- Alex and its add of Quinn
  w.line("You add Sam to your rejection whitelist.")
  w.line("Add who to your rejection whitelist?")
  w.line("You add Quinn to your rejection whitelist.")
  local said = said_since(w, echoes)
  check("a stray add reply leaves svof's adds alone: Alex is reported", said:find("doesn't know Alex", 1, true) ~= nil, said)
  check("and Quinn isn't", said:find("Quinn", 1, true) == nil, said)
  local state = w.svo.sk.rejection
  check("Alex is marked refused, Quinn isn't", state.refused.alex == true and state.refused.quinn == nil)
  check("Quinn stays on svof's copy of the whitelist", state.whitelist.quinn == "Quinn" and state.whitelist.alex == nil)
end

do
  local w = serverside_on({})
  w.svo.setserverignore("lovers")
  settle(w)
  w.line(NOBODY)
  settle(w)
  w.svo.me.lustlist.Alex, w.svo.me.lustlist.Quinn = true, true
  w.svo.signals["svo config changed"]:emit("lustlist")
  settle(w)
  local echoes = #w.echoes
  -- in the game's order: the refusal of the first add, then the second's add
  w.line("Add who to your rejection whitelist?")
  w.line("You have already added Quinn to your rejection whitelist.")
  local said = said_since(w, echoes)
  check("the refusal first: Alex is the one reported", said:find("doesn't know Alex", 1, true) ~= nil, said)
  local state = w.svo.sk.rejection
  check("the refusal first: Alex is marked refused, Quinn isn't",
    state.refused.alex == true and state.refused.quinn == nil and #state.adds == 0)
end

-- ===== serverside going off turns the game's rejection off =====

do
  local w = handed_over({ "Alex" })
  local from = #w.sent + 1
  w.svo.conf.serverside = false
  w.svo.signals["svo config changed"]:emit("serverside")
  settle(w)
  check("turning serverside off turns the game's rejection off", same(rejections(w, from), { "off" }),
    show(rejections(w, from)))
  local state = w.svo.sk.rejection
  check("and forgets the game's state", state.whitelist == nil and state.on == nil and state.confirmed == nil)
  from = #w.sent + 1
  w.svo.me.lustlist.Dana = true
  w.svo.signals["svo config changed"]:emit("lustlist")
  settle(w)
  check("later lust list changes send nothing", #rejections(w, from) == 0, show(rejections(w, from)))
end

-- ===== vignore lovers =====

do
  local w = handed_over({ "Alex" })
  local from = #w.sent + 1
  w.svo.setignore("lovers")
  settle(w)
  check("vignore lovers turns rejection off", same(rejections(w, from), { "off" }), show(rejections(w, from)))
  from = #w.sent + 1
  w.svo.unsetignore("lovers")
  settle(w)
  check("unignoring it turns rejection on again", same(rejections(w, from), { "on" }), show(rejections(w, from)))
end

-- ===== while logging in =====

do
  local w = handed_over({})
  w.svo.logging_in = true
  local from = #w.sent + 1
  w.svo.me.lustlist.Alex = true
  w.svo.signals["svo config changed"]:emit("lustlist")
  settle(w)
  check("while logging in, a lust list change sends nothing", #rejections(w, from) == 0, show(rejections(w, from)))
  w.svo.logging_in = false
  w.advance(2)
  check("once logged in, the sync goes out", same(rejections(w, from), { "whitelist add Alex" }),
    show(rejections(w, from)))
end

-- ===== serverside off: nothing at all =====

do
  local w = world.new({ class = "Magi" })
  w.svo.me.lustlist.Alex = true
  w.svo.serverignore.lovers = true
  w.svo.signals["svo config changed"]:emit("lustlist")
  settle(w)
  check("serverside off: no CURING REJECTION command", #rejections(w) == 0, show(rejections(w)))
end

if #failures == 0 then
  print(("ALL PASS (%d checks)"):format(checks))
else
  for _, f in ipairs(failures) do print("FAIL: " .. f) end
  print(("%d of %d checks failed"):format(#failures, checks))
  os.exit(1)
end
