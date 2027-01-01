--[[
Pipe puff counts, through tools/svof_world.lua and the real loaders.

  * Serverside refills pipes itself (the user, 2026-10-31), and svof counted
    a fill line only with its own fill in flight, so a pipe the server kept
    full read 0. A fill line under serverside with nothing in flight now
    refills the emptier of that herb's pipes, holding what the line names.
  * A puff came off the herb's first pipe whatever it held. It now comes
    off the first while it has any, then the second, and the label names
    what that pipe holds.
  * Filling the second pipe wrote the first one's contents and read the
    first one's puffs.
  * svof's own fill took one off the herb's count even when the mineral went
    in, and one refusal ended every fill in flight. Both now go by the name
    in the game's line.
  * The full line, which names no pipe, finished skullcap's fill before elm's
    and elm's before valerian's, whichever svof sent first, and took one off
    that herb's count though nothing went in. It now goes to the fill sent
    first, and is ignored after one that worked in the same paragraph.

  lua tools/test_pipe_puffs.lua
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

local function set_pipe(svo, herb, t)
  local pipe = svo.pipes[herb]
  for k, v in pairs(t) do pipe[k] = v end
  return pipe
end

local FILLS = {
  skullcap = { "You fill your pipe with a skullcap flower.", "skullcap", "You fill your pipe with a pinch of ground malachite.", "malachite" },
  elm = { "You fill your pipe with slippery elm.", "elm", "You fill your pipe with a pinch of ground cinnabar.", "cinnabar" },
  valerian = { "You fill your pipe with a valerian leaf.", "valerian", "You fill your pipe with a pinch of realgar crystals.", "realgar" },
}

local function already_full(w)
  w.env.line = "A briar pipe is full and will hold no more items."
  w.svo.valid.alreadyfull()
end

for herb, f in pairs(FILLS) do
  for i = 1, 3, 2 do
    local line, contents = f[i], f[i + 1]
    local w = world.new()
    local svo = w.svo
    svo.conf.serverside = true
    local pipe = set_pipe(svo, herb, { id = 101, puffs = 0, filledwith = 'x', maxpuffs = 10 })
    local hand = svo.rift.invcontents
    hand[f[2]], hand[f[4]] = 3, 3
    w.env.line = line
    svo.valid['fill' .. herb]()
    eq(pipe.puffs, 10, herb .. ": the server's fill refills the pipe (" .. line .. ")")
    eq(pipe.filledwith, contents, herb .. ": holding what the line names")
    eq(hand[contents], 2, herb .. ": and one comes off its count")
    eq(hand[f[2]] + hand[f[4]], 5, herb .. ": and none off the other's")
  end
end

do -- two pipes of one herb: the emptier
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = true
  local pipe = set_pipe(svo, 'skullcap', { id = 101, id2 = 102, puffs = 4, puffs2 = 0, filledwith = 'skullcap', filledwith2 = 'x' })
  w.env.line = FILLS.skullcap[3]
  svo.valid.fillskullcap()
  eq(pipe.puffs2, 10, "with two pipes, the emptier is refilled")
  eq(pipe.filledwith2, "malachite", "with what the line names")
  eq(pipe.puffs, 4, "and the other is left alone")
end

do -- a fill with both pipes level, from the live run: svo.pipe_refilled gave
   -- a fill of the second to the first, which then read as holding realgar
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = true
  local pipe = set_pipe(svo, 'valerian', { id = 535340, id2 = 688072, puffs = 10, puffs2 = 10,
    filledwith = 'valerian', filledwith2 = 'realgar', maxpuffs = 10, maxpuffs2 = 10 })
  w.env.line = FILLS.valerian[3]
  svo.valid.fillvalerian()
  eq(pipe.filledwith, "valerian", "level pipes: the first keeps its contents")
  eq(pipe.filledwith2, "realgar", "level pipes: the second holds what it did")
end

do -- the server names the pipe, whatever the counts say
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = true
  local pipe = set_pipe(svo, 'valerian', { id = 101, id2 = 102, puffs = 0, puffs2 = 7,
    filledwith = 'valerian', filledwith2 = 'valerian', maxpuffs = 10, maxpuffs2 = 10 })
  svo.pipe_filling("102")
  w.env.line = FILLS.valerian[3]
  svo.valid.fillvalerian()
  eq(pipe.puffs2, 10, "named pipe: the second is filled, though the first is emptier")
  eq(pipe.filledwith2, "realgar", "named pipe: holding what the line names")
  eq(pipe.puffs, 0, "named pipe: the first is left alone")
  eq(pipe.filledwith, "valerian", "named pipe: and keeps its contents")

  -- the name is for that fill only
  pipe.puffs, pipe.puffs2 = 0, 7
  w.env.line = FILLS.valerian[1]
  svo.valid.fillvalerian()
  eq(pipe.puffs, 10, "named pipe: the next fill goes by the counts again")
  eq(pipe.puffs2, 7, "named pipe: and leaves the second")
end

do -- a pipe svof doesn't track: nothing it counts changes
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = true
  local pipe = set_pipe(svo, 'elm', { id = 101, id2 = 102, puffs = 2, puffs2 = 3, filledwith = 'elm', filledwith2 = 'elm' })
  svo.pipe_filling("999")
  w.env.line = FILLS.elm[1]
  svo.valid.fillelm()
  eq(pipe.puffs, 2, "untracked pipe: the first is left alone")
  eq(pipe.puffs2, 3, "untracked pipe: the second is left alone")
end

do -- a name with no fill after it is gone by the prompt
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = true
  local pipe = set_pipe(svo, 'elm', { id = 101, id2 = 102, puffs = 0, puffs2 = 3, filledwith = 'elm', filledwith2 = 'elm' })
  svo.pipe_filling("102")
  w.prompt()
  w.env.line = FILLS.elm[1]
  svo.valid.fillelm()
  eq(pipe.puffs, 10, "stale name: the prompt clears it, so the emptier is filled")
  eq(pipe.puffs2, 3, "stale name: and the named pipe is left alone")
end

do -- the trigger that reads the server's line
  local dir = "src/triggers/svo (aliases, triggers)/svo/General/Server-side commands/"
  local f = assert(io.open(dir .. "triggers.json", "r"))
  local json = f:read("*a")
  f:close()
  eq(json:find('PUT [A-Z ]+ IN (', 1, true) ~= nil, true, "the trigger's pattern is there")
  f = assert(io.open(dir .. "Server_pipe_fill.lua", "r"))
  local script = f:read("*a")
  f:close()
  eq(script, "svo.pipe_filling(matches[2])", "and passes the pipe's number")
end

-- the player's own smokes and tap-outs, from the live run: svof held 9 puffs
-- after 9 smokes had emptied the pipe, and 10 on a tapped-out one
-- The Smoke trigger is multiline and ends in a one-line spacer, so Mudlet runs
-- its script and its children on the line after the drag line, with the drag
-- line as its first match (review of #906)
local PROMPT = "4926h, 4926m, 21200e, 22106w  exckdb---"
local function smoke_trigger(w, drag)
  w.env.line = PROMPT
  w.env.multimatches = { { drag }, {} }
  w.svo.pipe_smoke_line()
end
local function smoke(w, drag, ...)
  w.env.lastCommands = { ... }
  smoke_trigger(w, drag)
  w.svo.valid.smoke1()
  w.svo.valid.smoke2()
end
local DRAG = "You take a long drag of valerian off your pipe."
local function two_valerian(svo, t)
  local base = { id = 101, id2 = 102, puffs = 5, puffs2 = 5, filledwith = 'valerian', filledwith2 = 'realgar' }
  for k, v in pairs(t or {}) do base[k] = v end
  return set_pipe(svo, 'valerian', base)
end

do -- by ID: that pipe, in either place
  local w = world.new()
  local pipe = two_valerian(w.svo, { filledwith2 = 'valerian' })
  smoke(w, DRAG, "smoke 101")
  eq(pipe.puffs, 4, "own smoke: the pipe it named")
  eq(pipe.puffs2, 5, "own smoke: and not the other")
  smoke(w, DRAG, "smoke 102")
  eq(pipe.puffs2, 4, "own smoke: the second, when that's what it named")
  eq(pipe.puffs, 4, "own smoke: leaving the first")
  for _ = 1, 6 do smoke(w, DRAG, "smoke 101") end
  eq(pipe.puffs, 0, "own smoke: stops at 0")
end

do -- by name: what the line says was smoked
  local w = world.new()
  local pipe = two_valerian(w.svo)
  smoke(w, "You take a long drag of realgar off your pipe.", "smoke realgar")
  eq(pipe.puffs2, 4, "by name: the pipe holding what the line names")
  eq(pipe.puffs, 5, "by name: not the other")
  smoke(w, DRAG)
  eq(pipe.puffs, 4, "with nothing sent: still the line's")
end

do -- an older SMOKE <id> of the same herb's other pipe doesn't decide either,
   -- when the pipes hold different things and the line names one
  local w = world.new()
  local pipe = two_valerian(w.svo)
  smoke(w, DRAG, "look", "kill rat", "smoke 102")
  eq(pipe.puffs, 4, "stale ID of the herb's other pipe: the pipe holding what the line names")
  eq(pipe.puffs2, 5, "stale ID of the herb's other pipe: not the pipe it named")
end

do -- an older SMOKE <id> of another herb doesn't decide
  local GURGLE = "Your draw is accompanied by a deep gurgling sound before a series of shining bubbles erupt from the bowl of your pipe."
  local w = world.new()
  local pipe = two_valerian(w.svo)
  local elm = set_pipe(w.svo, 'elm', { id = 201, puffs = 7, filledwith = 'elm' })
  smoke(w, "You take a long drag of slippery elm off your pipe.", "smoke 101")
  eq(elm.puffs, 6, "stale ID: the line's herb is charged")
  eq(pipe.puffs, 5, "stale ID: not the pipe it named")
  -- nor which of the line's herb's pipes it charges
  smoke(w, "You take a long drag of slippery elm off your pipe.", "smoke 102")
  eq(elm.puffs, 5, "stale ID of a second pipe: still the line's herb's first")
  eq(pipe.puffs2, 5, "stale ID of a second pipe: not the pipe it named")
  -- the line names no herb, so the command does
  smoke(w, GURGLE, "smoke 201")
  eq(elm.puffs, 4, "a line with no herb: the pipe the command named")
  smoke(w, GURGLE, "smoke 999")
  eq(elm.puffs, 4, "a line with no herb and an unknown pipe: nothing")
  -- a pipe svof doesn't track, though the line names a herb it does
  smoke(w, "You take a long drag of slippery elm off your pipe.", "smoke 999")
  eq(elm.puffs, 4, "a line with a herb and an unknown pipe: nothing")
  eq(pipe.puffs + pipe.puffs2, 10, "a line with a herb and an unknown pipe: nor any other pipe")
end

do -- the drag line comes from the trigger's match, not the line it runs on
  local w = world.new()
  local elm = set_pipe(w.svo, 'elm', { id = 201, puffs = 7, filledwith = 'elm' })
  smoke(w, "You take a long drag of slippery elm off your pipe.", "smoke elm")
  eq(elm.puffs, 6, "by name with nothing else to go on: the line's herb")
  w.env.multimatches = {}
  w.env.line = "You take a long drag of slippery elm off your pipe."
  w.svo.pipe_smoke_line()
  w.svo.valid.smoke1()
  w.svo.valid.smoke2()
  eq(elm.puffs, 6, "with no match to read, nothing is counted")
end

do -- counted once
  local w = world.new()
  local svo = w.svo
  local pipe = two_valerian(svo)
  smoke(w, DRAG, "smoke 101")
  svo.valid.smoke1()
  svo.valid.smoke2()
  eq(pipe.puffs, 4, "the children running again count nothing more")

  -- a cure answered it, so its action counts it, not this
  w.env.lastCommands = { "smoke 101" }
  smoke_trigger(w, DRAG)
  svo.smoke_cure = true
  svo.valid.smoke2()
  eq(pipe.puffs, 4, "a cure answered it: nothing here")

  svo.conf.arena = true
  smoke(w, DRAG, "smoke 101")
  eq(pipe.puffs, 4, "the arena counts nothing")
end

do -- a smoke of svof's in flight isn't the player's
  local w = world.new()
  local svo = w.svo
  local pipe = set_pipe(svo, 'elm', { id = 201, puffs = 7, filledwith = 'elm' })
  svo.doaction(svo.dict.aeon.smoke)
  eq(svo.actions.aeon_smoke ~= nil, true, "svof's smoke is in flight")
  smoke(w, "You take a long drag of slippery elm off your pipe.", "smoke 201")
  eq(pipe.puffs, 7, "svof's own smoke doesn't count here")
end

do -- tap-outs
  local w = world.new()
  local svo = w.svo
  local pipe = two_valerian(svo)
  w.env.lastCommands = { "empty 102" }
  svo.valid.pipe_emptied()
  eq(pipe.puffs2, 0, "tap-out: the pipe EMPTY named")
  eq(pipe.puffs, 5, "tap-out: not the other")
  w.env.lastCommands = { "look", "empty 101" }
  svo.valid.pipe_emptied()
  eq(pipe.puffs, 0, "tap-out: the first, when that's what it named")

  pipe.puffs, pipe.puffs2 = 5, 5
  w.env.lastCommands = { "empty 999" }
  svo.valid.pipe_emptied()
  eq(pipe.puffs + pipe.puffs2, 10, "tap-out of an untracked pipe: nothing")
  w.env.lastCommands = { "empty pipe", "empty 101" }
  svo.valid.pipe_emptied()
  eq(pipe.puffs, 5, "the latest EMPTY names no pipe, so an older one doesn't decide")
  w.env.lastCommands = { "smoke 101" }
  svo.valid.pipe_emptied()
  eq(pipe.puffs, 5, "no EMPTY sent: nothing")
end

do -- a fill after a tap-out goes in the empty pipe, whatever the other holds
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = true
  local pipe = two_valerian(svo, { puffs = 10, puffs2 = 0, filledwith2 = 'realgar' })
  w.env.line = FILLS.valerian[1]
  svo.valid.fillvalerian()
  eq(pipe.puffs2, 10, "own fill: the empty pipe")
  eq(pipe.filledwith2, "valerian", "own fill: holding what the line names")
  eq(pipe.puffs, 10, "own fill: the other is as it was")
end

do -- the Smoke trigger keeps its line for its children
  local f = assert(io.open("src/triggers/svo (aliases, triggers)/svo/General/Smoke.lua", "r"))
  local script = f:read("*a")
  f:close()
  eq(script:find("svo.pipe_smoke_line()", 1, true) ~= nil, true, "the Smoke trigger keeps its line")
end

do -- not serverside, and nothing of svof's in flight: not a fill of svof's
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = false
  local pipe = set_pipe(svo, 'elm', { id = 101, puffs = 2 })
  w.env.line = FILLS.elm[1]
  svo.valid.fillelm()
  eq(pipe.puffs, 2, "without serverside, a fill line with nothing in flight changes nothing")
end

do -- a puff off the first pipe while it has any
  local w = world.new()
  local svo = w.svo
  local pipe = set_pipe(svo, 'skullcap', { id = 101, id2 = 102, puffs = 3, puffs2 = 5, filledwith = 'skullcap', filledwith2 = 'malachite' })
  w.echoes = {}
  svo.sk.skullcap_smokepuff()
  eq(pipe.puffs, 2, "a puff comes off the first pipe while it has any")
  eq(pipe.puffs2, 5, "and leaves the second")
  eq(table.concat(w.echoes), " (2 skullcap left)", "and says what's left in it")
end

do -- then the second
  local w = world.new()
  local svo = w.svo
  local pipe = set_pipe(svo, 'skullcap', { id = 101, id2 = 102, puffs = 0, puffs2 = 5, filledwith = 'skullcap', filledwith2 = 'malachite' })
  w.echoes = {}
  svo.sk.skullcap_smokepuff()
  eq(pipe.puffs2, 4, "with the first empty, a puff comes off the second")
  eq(table.concat(w.echoes), " (4 malachite left)", "and the label names what the second holds")
end

do -- one pipe, and arena
  local w = world.new()
  local svo = w.svo
  local pipe = set_pipe(svo, 'valerian', { id = 101, id2 = 0, puffs = 0 })
  svo.sk.valerian_smokepuff()
  eq(pipe.puffs, 0, "one pipe at 0 stays at 0")
  svo.conf.arena = true
  pipe.puffs = 3
  svo.sk.valerian_smokepuff()
  eq(pipe.puffs, 3, "and the arena counts nothing")
end

do -- filling the second pipe
  local w = world.new()
  local svo = w.svo
  svo.conf.curemethod = 'conconly'
  svo.rift.invcontents.skullcap, svo.rift.riftcontents.skullcap = 5, 5
  local pipe = set_pipe(svo, 'skullcap', { id = 101, id2 = 102, puffs = 3, puffs2 = 0, filledwith = 'malachite', filledwith2 = 'x' })
  w.sent = {}
  svo.sk.asyncfill('skullcap', 102)
  eq(pipe.filledwith2, 'skullcap', "filling the second pipe names what it holds")
  eq(pipe.filledwith, 'malachite', "and leaves the first one's")
  eq(table.concat(w.sent, "; "), "outr skullcap; put skullcap in 102", "and doesn't empty it for the first one's puffs")
  pipe.filledwith2 = 'x'
  w.sent = {}
  svo.sk.syncfill('skullcap', 102)
  eq(pipe.filledwith2, 'skullcap', "and so does a fill in slow curing")
  eq(table.concat(w.sent, "; "), "put skullcap in 102", "without emptying it")
end

do -- which of the herb and the mineral a pipe is filled with, with both in the rift
  local w = world.new()
  local svo = w.svo
  set_pipe(svo, 'skullcap', { id = 101, id2 = 0, puffs = 0 })
  svo.rift.riftcontents.skullcap, svo.rift.riftcontents.malachite = 100, 100
  svo.me.curelist.skullcap = 'skullcap'
  for method, want in pairs({ conconly = 'skullcap', preferconc = 'skullcap', prefercustom = 'skullcap',
      prefertrans = 'malachite', transonly = 'malachite' }) do
    svo.conf.curemethod = method
    for _, fill in ipairs({ 'asyncfill', 'syncfill' }) do
      w.sent = {}
      svo.sk[fill]('skullcap', 101)
      eq(w.sent[1], "outr " .. want, method .. " takes out the " .. want .. " in " .. fill)
    end
  end
end

do -- svof's own fill takes one off the count of what went in the pipe, the herb
   -- or the mineral, and a fill the game refuses empties that count
  for herb, f in pairs(FILLS) do
    for method, m in pairs({ conconly = { f[1], f[2], f[4] }, transonly = { f[3], f[4], f[2] } }) do
      local line, contents, other = m[1], m[2], m[3]
      for puffs, id in pairs({ puffs = 101, puffs2 = 102 }) do
        local w = world.new()
        local svo = w.svo
        svo.conf.serverside, svo.conf.curemethod = false, method
        local hand, pipe = svo.rift.invcontents, svo.pipes[herb]
        local function remember_other()
          pipe.filledwith, pipe.filledwith2 = other, other
          svo.sys.last_used['fill' .. herb .. '_physical'] = other
        end
        local function empty_pipe(held)
          -- both pipes last held the other of the two, and only this one is empty
          set_pipe(svo, herb, { id = 101, id2 = 102, puffs = 6, puffs2 = 6 })
          remember_other()
          pipe[puffs] = 0
          hand[contents], hand[other] = held, 3
        end
        local function fill(held)
          empty_pipe(held)
          svo.doaction(svo.dict['fill' .. herb].physical)
        end
        local function landed()
          w.env.line = line
          svo.valid['fill' .. herb]()
          w.prompt()
        end
        local label = string.format("%s in pipe %d", contents, id)

        fill(3)
        eq(w.sent[#w.sent], "put " .. contents .. " in " .. id, label .. ": svof fills it")
        landed()
        eq(hand[contents], 2, label .. ": one comes off its count")
        eq(hand[other], 3, label .. ": and none off the " .. other .. "'s")

        fill(0)
        landed()
        eq(hand[contents], 0, label .. ": a count of none stays at none")
        eq(hand[other], 3, label .. ": and the " .. other .. "'s as it was")
        eq(pipe[puffs], 10, label .. ": svof counts a fill with none in hand")
        eq(pipe.puffs + pipe.puffs2, 16, label .. ": and only in that pipe")

        fill(3)
        remember_other()
        landed()
        eq(hand[contents], 2, label .. ", remembered as " .. other .. ": one comes off what the line names")
        eq(hand[other], 3, label .. ", remembered as " .. other .. ": and none off the " .. other .. "'s")

        fill(3)
        already_full(w)
        w.prompt()
        eq(pipe[puffs], 10, label .. ", full already: svof takes it as full")
        eq(hand[contents], 3, label .. ", full already: nothing comes off its count")
        eq(hand[other], 3, label .. ", full already: nor off the " .. other .. "'s")
        -- svo.actionfinished catches an error in completed() and links it as (e!)
        eq(table.concat(w.links, "\n"):find("(e!)", 1, true), nil, label .. ", full already: and the fill completes cleanly")

        empty_pipe(3)
        svo.conf.aillusion = false
        eq(w.inflight(), "", label .. ", anti-illusion off: nothing of svof's is in flight")
        landed()
        svo.conf.aillusion = true
        eq(hand[contents], 2, label .. ", anti-illusion off: one comes off what the line names")
        eq(hand[other], 3, label .. ", anti-illusion off: and none off the " .. other .. "'s")

        fill(3)
        svo.valid.no_refill_herb(other)
        eq(w.inflight(), "fill" .. herb .. "_physical", label .. ": a refusal naming the " .. other .. " ends nothing")
        eq(hand[contents], 3, label .. ": and changes no count of the " .. contents)
        eq(hand[other], 3, label .. ": nor of the " .. other)
        landed()
        eq(hand[contents], 2, label .. ": and the fill then lands, off its own count")
        eq(hand[other], 3, label .. ": and not off the " .. other .. "'s")

        for _, slow in ipairs({ false, true }) do
          local label = label .. (slow and " in slow curing" or "")
          svo.sys.sync = slow
          svo.signals.changecuring:emit()
          fill(3)
          local refused_timer = svo.actions['fill' .. herb .. '_physical'].timerid
          svo.valid.no_refill_herb(contents)
          eq(hand[contents], 0, label .. ": a refused fill empties its count")
          eq(hand[other], 3, label .. ": and not the " .. other .. "'s")
          eq(w.inflight(), "", label .. ": and svof stops waiting for it")
          eq(pipe[puffs], 0, label .. ": and the pipe is still empty")
          eq(pipe.puffs + pipe.puffs2, 6, label .. ": and the other pipe as it was")
          w.sent = {}
          svo.doaction(svo.dict['fill' .. herb].physical)
          eq(w.sent[1], "outr " .. contents, label .. ": and the next fill takes it out of the rift")
          eq(w.timers[refused_timer], nil, label .. ": and the refused one's time-out is gone")

          fill(3)
          already_full(w)
          w.prompt()
          eq(pipe[puffs], 10, label .. ", full after the refusal: svof takes it as full")
          eq(hand[contents], 3, label .. ", full after the refusal: and nothing comes off its count")
          eq(w.inflight(), "", label .. ", full after the refusal: and svof stops waiting for it")
        end
      end
    end
  end
end

do -- a pipe that was full already, in the paragraph of a fill that worked, or
   -- ahead of one
  -- each pair of fills, in the order sent
  local sent = { { "elm", "valerian" }, { "elm", "skullcap" }, { "valerian", "skullcap" },
    { "valerian", "elm" }, { "skullcap", "elm" }, { "skullcap", "valerian" } }
  for method, m in pairs({ conconly = { 1, 2, 4 }, transonly = { 3, 4, 2 } }) do
    local line, used, unused = m[1], m[2], m[3] -- their places in FILLS
    local function start(herbs)
      local w = world.new()
      local svo = w.svo
      local hand = svo.rift.invcontents
      svo.conf.serverside, svo.conf.curemethod = false, method
      for n, herb in ipairs(herbs) do
        set_pipe(svo, herb, { id = 100 + n, puffs = 0, filledwith = 'x' })
        hand[FILLS[herb][used]], hand[FILLS[herb][unused]] = 3, 3
        svo.doaction(svo.dict['fill' .. herb].physical)
      end
      local function lands(herb)
        w.env.line = FILLS[herb][line]
        svo.valid['fill' .. herb]()
      end
      return w, svo, hand, lands
    end

    for herb in pairs(FILLS) do
      local w, svo, hand, lands = start({ herb })
      local label = method .. ", " .. herb .. " lands and is then full"
      lands(herb)
      already_full(w)
      w.prompt()
      eq(hand[FILLS[herb][used]], 2, label .. ": one comes off what went in")
      eq(hand[FILLS[herb][unused]], 3, label .. ": and none off the other")
      eq(svo.pipes[herb].puffs, 10, label .. ": the pipe is full")
      eq(w.inflight(), "", label .. ": nothing is in flight")
    end

    for _, pair in ipairs(sent) do
      local first, second = pair[1], pair[2]
      for landing, other in pairs({ [first] = second, [second] = first }) do
        local w, svo, hand, lands = start(pair)
        local label = method .. ", " .. first .. " then " .. second .. " sent, " .. landing .. " lands, then full, with " .. other .. " in flight"
        lands(landing)
        already_full(w)
        w.prompt()
        eq(hand[FILLS[landing][used]], 2, label .. ": one comes off what " .. landing .. " used")
        eq(hand[FILLS[landing][unused]], 3, label .. ": none off its other")
        eq(hand[FILLS[other][used]], 3, label .. ": none off what " .. other .. " uses")
        eq(hand[FILLS[other][unused]], 3, label .. ": nor off its other")
        eq(w.inflight(), "fill" .. other .. "_physical", label .. ": " .. other .. " is still in flight")
      end

      local w, svo, hand, lands = start(pair)
      local label = method .. ", full ahead of " .. first .. " and " .. second
      already_full(w)
      w.prompt()
      eq(w.inflight(), "fill" .. second .. "_physical", label .. ": it finishes " .. first)
      eq(svo.pipes[first].puffs, 10, label .. ": " .. first .. "'s pipe is full")
      lands(second)
      w.prompt()
      eq(w.inflight(), "", label .. ": and " .. second .. " then lands")
      eq(svo.pipes[second].puffs, 10, label .. ": " .. second .. "'s pipe is full")
      eq(hand[FILLS[second][used]], 2, label .. ": one comes off what " .. second .. " used")
      eq(hand[FILLS[second][unused]], 3, label .. ": none off its other")
      eq(hand[FILLS[first][used]], 3, label .. ": none off what " .. first .. " uses")
      eq(hand[FILLS[first][unused]], 3, label .. ": nor off its other")
    end
  end
end

do -- svof's own fills, sent at a prompt in the shipped order and in one the
   -- player changed: a full line goes to the fill sent first. With one prompt at
   -- the end, when the full pipe's fill wasn't sent first, an earlier fill has a
   -- claim, so the line is ignored and the full pipe's fill is left to its
   -- time-out
  local herbs = { "elm", "valerian", "skullcap" }
  local function run(changed, sent, full, each)
    local w = world.new({ paused = false, priorities = true })
    local svo, env = w.svo, w.env
    svo.conf.serverside, svo.conf.curemethod, svo.conf.relight, svo.sys.canoutr = false, 'conconly', false, true
    local hand, game = svo.rift.invcontents, {}
    for n, herb in ipairs(herbs) do
      set_pipe(svo, herb, { id = 100 + n, puffs = 0 })
      svo.rift.riftcontents[herb], hand[herb], game[herb] = 50, 3, 3
    end
    if changed then svo.prio_swap('fillskullcap', 'physical', 'fillelm', 'physical') end
    local label = string.format("%s sent, %s's pipe full, %s", sent, full, each and "a prompt after each answer" or "one prompt at the end")

    w.sent = {}
    w.prompt()
    w.advance(0.1)
    svo.conf.paused = true -- so the prompts below send nothing
    local commands, order = table.concat(w.sent, " "), {}
    for herb in commands:gmatch("put (%w+) in") do order[#order + 1] = herb end
    eq(table.concat(order, ", "), sent, label .. ": the order sent")
    for herb in commands:gmatch("outr (%w+)") do
      game[herb] = game[herb] + 1
      env.matches = { "", "1", herb, "49" }
      svo.riftremoved()
    end

    for _, herb in ipairs(order) do
      if herb == full then
        already_full(w)
      else
        game[herb] = game[herb] - 1
        env.line = FILLS[herb][1]
        svo.valid['fill' .. herb]()
      end
      if each then w.prompt() end
    end
    w.prompt()

    local ignored = not each and full ~= sent:match("^%a+")
    for _, herb in ipairs(herbs) do
      eq(hand[herb], game[herb], label .. ": " .. herb .. "'s count is the game's")
      eq(svo.pipes[herb].puffs, (ignored and herb == full) and 0 or 10, label .. ": " .. herb .. "'s puffs")
    end
    eq(w.inflight(), ignored and "fill" .. full .. "_physical" or "", label .. ": what's in flight")
  end

  for _, full in ipairs(herbs) do
    for _, each in ipairs({ true, false }) do
      run(false, "elm, valerian, skullcap", full, each)
      run(true, "skullcap, valerian, elm", full, each)
    end
  end
end

do -- a pipe that was full already with no fill of svof's in flight: the player's own
  local w = world.new()
  local svo = w.svo
  svo.conf.serverside = false
  for _, ai in ipairs({ true, false }) do
    svo.conf.aillusion = ai
    for herb in pairs(FILLS) do set_pipe(svo, herb, { id = 101, puffs = 4 }) end
    local label = "full with nothing in flight, anti-illusion " .. (ai and "on" or "off")
    eq(pcall(already_full, w), true, label .. ": no error")
    w.prompt()
    for herb in pairs(FILLS) do eq(svo.pipes[herb].puffs, 4, label .. ": " .. herb .. "'s pipe is as it was") end
  end
end

do -- a full line looks at the fills only, not at what else is in flight
  for _, claimed in ipairs({ false, true }) do
    local w = world.new()
    local svo = w.svo
    svo.conf.serverside, svo.conf.curemethod = false, 'conconly'
    set_pipe(svo, 'elm', { id = 101, puffs = 0 })
    svo.rift.invcontents.elm = 3
    svo.checkaction(svo.dict.healhealth.sip, true) -- sent before the fill
    svo.doaction(svo.dict.fillelm.physical)
    if claimed then svo.lifevision.add(svo.actions.healhealth_sip.p) end
    already_full(w)
    w.prompt()
    local label = "full with a sip in flight" .. (claimed and " that has worked" or "")
    eq(svo.pipes.elm.puffs, 10, label .. ": elm's pipe is full")
    eq(w.inflight(), claimed and "" or "healhealth_sip", label .. ": what's still in flight")
  end
end

do -- three fills in one paragraph, answered in the order sent, one of them
   -- refused
  local sent = { "elm", "valerian", "skullcap" }
  for _, refused in ipairs(sent) do
    local w = world.new()
    local svo = w.svo
    local hand = svo.rift.invcontents
    svo.conf.serverside, svo.conf.curemethod = false, 'conconly'
    for n, herb in ipairs(sent) do
      set_pipe(svo, herb, { id = 100 + n, puffs = 0, filledwith = 'x' })
      hand[herb] = 3
      svo.doaction(svo.dict['fill' .. herb].physical)
    end
    for _, herb in ipairs(sent) do
      if herb == refused then svo.valid.no_refill_herb(herb) else
        w.env.line = FILLS[herb][1]
        svo.valid['fill' .. herb]()
      end
    end
    w.prompt()
    for _, herb in ipairs(sent) do
      local label = refused .. " refused in its turn: " .. herb
      eq(hand[herb], herb == refused and 0 or 2, label .. "'s count")
      eq(svo.pipes[herb].puffs, herb == refused and 0 or 10, label .. "'s pipe")
    end
    eq(w.inflight(), "", refused .. " refused in its turn: nothing is in flight")
  end
end

do -- three fills in flight at once, and one refused: only it ends, and the other
   -- two land
  local herbs = { "elm", "skullcap", "valerian" }
  -- by the herb whose fill is refused: the other two, and the counts in hand
  -- afterwards, of what each fill used / of the one it didn't
  local cases = {
    elm = { "skullcap", "valerian", counts = "elm 0/3, skullcap 2/3, valerian 2/3" },
    skullcap = { "elm", "valerian", counts = "elm 2/3, skullcap 0/3, valerian 2/3" },
    valerian = { "elm", "skullcap", counts = "elm 2/3, skullcap 2/3, valerian 0/3" },
  }
  for method, m in pairs({ conconly = { 1, 2, 4 }, transonly = { 3, 4, 2 } }) do
    local line, used, unused = m[1], m[2], m[3] -- their places in FILLS
    for refused, others in pairs(cases) do
      local w = world.new()
      local svo = w.svo
      local hand = svo.rift.invcontents
      svo.conf.serverside, svo.conf.curemethod = false, method
      for n, herb in ipairs(herbs) do
        set_pipe(svo, herb, { id = 100 + n, puffs = 0, filledwith = 'x' })
        hand[FILLS[herb][used]], hand[FILLS[herb][unused]] = 3, 3
        svo.doaction(svo.dict['fill' .. herb].physical)
      end
      local function counts()
        local t = {}
        for n, herb in ipairs(herbs) do
          t[n] = string.format("%s %d/%d", herb, hand[FILLS[herb][used]], hand[FILLS[herb][unused]])
        end
        return table.concat(t, ", ")
      end
      local label = method .. ", " .. refused .. " refused"

      svo.valid.no_refill_herb("vial148733")
      eq(w.inflight(), "fillelm_physical, fillskullcap_physical, fillvalerian_physical", label .. ": a vial ends no fill")
      eq(counts(), "elm 3/3, skullcap 3/3, valerian 3/3", label .. ": and empties no count")

      svo.valid.no_refill_herb(FILLS[refused][used])
      eq(w.inflight(), string.format("fill%s_physical, fill%s_physical", others[1], others[2]), label .. ": the other two are still in flight")
      for _, herb in ipairs(others) do
        w.env.line = FILLS[herb][line]
        svo.valid['fill' .. herb]()
      end
      w.prompt()
      for _, herb in ipairs(others) do eq(svo.pipes[herb].puffs, 10, label .. ": " .. herb .. " lands") end
      eq(counts(), others.counts, label .. ": each count")
    end
  end
end

do -- one pipe after the other in the same svof, out of slow curing and in it:
   -- each fill comes off what went in its own pipe
  for herb, f in pairs(FILLS) do
    local w = world.new()
    local svo = w.svo
    local hand, plant, mineral = svo.rift.invcontents, f[2], f[4]
    svo.conf.serverside = false
    for _, slow in ipairs({ false, true }) do
      svo.sys.sync = slow
      svo.signals.changecuring:emit()
      local pipe = set_pipe(svo, herb, { id = 101, id2 = 102, puffs = 0, puffs2 = 0, filledwith = 'x', filledwith2 = 'x' })
      hand[plant], hand[mineral] = 3, 3
      local function fill(method, line)
        svo.conf.curemethod = method
        svo.doaction(svo.dict['fill' .. herb].physical)
        w.env.line = line
        svo.valid['fill' .. herb]()
        w.prompt()
        return string.format("herb %d, mineral %d, puffs %d and %d", hand[plant], hand[mineral], pipe.puffs, pipe.puffs2)
      end
      local label = herb .. (slow and " in slow curing" or "")
      eq(fill('transonly', f[3]), "herb 3, mineral 2, puffs 10 and 0", label .. ": the mineral in the first pipe")
      eq(fill('conconly', f[1]), "herb 2, mineral 2, puffs 10 and 10", label .. ": then the herb in the second")
    end
  end
end

do -- the trigger that reads the game's refusal
  local dir = "src/triggers/svo (aliases, triggers)/svo/Herb tracker/"
  local json = world.read_file(dir .. "triggers.json")
  eq(json:find([=["^You hold no \"(\\w+)\"\\.$"]=], 1, true) ~= nil, true, "the refusal's pattern captures the name")
  local script = world.read_file(dir .. "svo_no_refill_herb.lua")
  eq(script, "svo.valid.no_refill_herb(multimatches[2][2])", "and the trigger passes it")
end

print(string.format("%d checks, %d failures", checks, #failures))
for _, f in ipairs(failures) do print("FAIL " .. f) end
if #failures > 0 then os.exit(1) end
print("ALL PASS")
