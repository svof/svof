--[[
Tests tools/dict_behaviour.lua, the behavioural description of every
svo.dict entry that tools/compare_dict_behaviour.py compares between two
revisions.

A gate for rewriting entries is only worth something if it says "same" for
a rewrite that does the same thing, says "different" for one that doesn't,
and says where. So this loads the real dictionary, plants changes in a copy
of its source (svof_world's patch option), and checks both:

  * rewrites that change nothing describe the same: conditions checked in
    another order, an entry written as a constructor over its own name (the
    shape basicaff and basicdef conversions take), two independent
    statements swapped, and a read whose value is ignored
  * mistakes are caught, in exactly the states they change: a name dropped
    from fillskullcap's list of afflictions that hold it back (the check
    the single-source plan asks for), weakness's in-flight guard dropped, a
    pipe swapped, a balance swapped, a cure list reordered, a counted
    unknown no longer taken down, rmaff replaced by clearing affs, and
    darkshade's oldhp check reversed, which only an argument shows
  * the model it rests on: which inputs weakness's isadvisable has and what
    it gives in each state, descriptions the same on a second run, and the
    same whichever order the entries are described in, for Infernal and
    for Alchemist
  * a signal handler is named as it was connected: a second name for its
    function changes nothing, one whose name can't be told isn't given
    another's, and one never connected isn't recorded as blocked
  * what a call leaves behind: a flag in a plain table on svo
    (svo.ignore.extispicy), the fields of a new affl record (paradox's
    herb), the signal handlers it blocks (recklessness's onremoved), and
    the timers and signal handlers it leaves, which are run once and only
    once; and the limb and affliction names a function is given, parry's
    spaced ones included
  * B.against on a mutated copy of the source tree finds each mistake that
    only those show (blackout's and rebounding's timers, paradox's herb, a
    fizzled salve's limb, extispicy's ignore flag) and nothing else
  * B.against on this tree against itself finds nothing, and counts the
    matches that rest on a partial description

It proves the harness, not svof: nothing here is about Mudlet or the game.
The mutated copies go in the temp directory (TEMP, TMP or TMPDIR) and are
removed at the end.

Run: lua tools/test_dict_behaviour.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local B = dofile("tools/dict_behaviour.lua")

local checks, failures = 0, 0
local function check(desc, ok, detail)
  checks = checks + 1
  if not ok then
    failures = failures + 1
    print("FAIL " .. desc .. (detail and (": " .. tostring(detail)) or ""))
  end
end

local CLASS = "Infernal"
local base = B.new({ class = CLASS })

-- The dictionary's source with edits, each a plain-text replacement inside
-- one entry ("\n    <name> = {", or "\n    svo.dict.<name> = {" for one a
-- skillset adds, up to the next entry), which must appear there exactly
-- once.
local function apply_edits(src, edits)
  for _, e in ipairs(edits) do
    local entry, old, new = e[1], e[2], e[3]
    local head = "\n    " .. entry .. " = {\n"
    local s = src:find(head, 1, true)
    if not s then
      head = "\n    svo.dict." .. entry .. " = {\n"
      s = src:find(head, 1, true)
    end
    assert(s, "no entry " .. entry .. " in the dictionary")
    local stop = src:find("\n    [%w_.]+ = [{(]", s + #head) or #src
    local a, b = src:find(old, s, true)
    assert(a and b <= stop, "not found in " .. entry .. ": " .. old)
    local again = src:find(old, b + 1, true)
    assert(not (again and again <= stop), "more than once in " .. entry .. ": " .. old)
    src = src:sub(1, a - 1) .. new .. src:sub(b + 1)
  end
  return src
end

-- A copy of svof with those edits, for CLASS unless another is given.
local function patched(edits, class)
  return B.new({ class = class or CLASS, patch = function(name, src)
    if name ~= "dict" then return src end
    return apply_edits(src, edits)
  end })
end

-- The same edits in a copy of the source tree in a new directory, for
-- B.against to compare with this one, as compare_dict_behaviour.py has it
-- do with an older revision. Only what svof_world loads is copied.
-- -> the directory, ending in a slash
local world = dofile("tools/svof_world.lua")
local WINDOWS = package.config:sub(1, 1) == "\\"
local trees = {}
local function mutated_tree(edits)
  local tmp = (os.getenv("TEMP") or os.getenv("TMP") or os.getenv("TMPDIR") or "/tmp"):gsub("\\", "/"):gsub("/$", "")
  local root = string.format("%s/dict_behaviour_test_%d_%d_%d/", tmp, os.time(), math.floor(os.clock() * 1000),
    #trees + 1)
  trees[#trees + 1] = root
  local files = { "src/resources/default_prios" }
  for _, path in ipairs(world.SCRIPTS) do files[#files + 1] = "src/scripts/" .. path end
  for _, l in ipairs(world.LOADERS) do files[#files + 1] = "src/scripts/" .. l[2] end
  -- the edits first, so a bad one leaves no directory behind
  local sources = {}
  for i, path in ipairs(files) do
    sources[i] = world.read_file(path)
    if path:find("Dictionary_of_actions", 1, true) then sources[i] = apply_edits(sources[i], edits) end
  end
  local made = {}
  for i, path in ipairs(files) do
    local dir = (root .. path):match("^(.*)/[^/]*$")
    if not made[dir] then
      made[dir] = true
      local ok
      if WINDOWS then ok = os.execute('mkdir "' .. dir:gsub("/", "\\") .. '" 2>nul')
      else ok = os.execute("mkdir -p '" .. dir .. "'") end
      assert(ok == true or ok == 0, "could not make " .. dir)
    end
    local f = assert(io.open(root .. path, "wb"))
    f:write(sources[i])
    f:close()
  end
  return root
end
local function remove_trees()
  for _, root in ipairs(trees) do
    -- only ever one this test made
    assert(root:find("/dict_behaviour_test_%d+_%d+_%d+/$"))
    if WINDOWS then os.execute('rmdir /s /q "' .. root:gsub("/", "\\") .. '"')
    else os.execute("rm -rf '" .. root .. "'") end
  end
end

-- B.against on a tree, quietly: -> whether nothing differs, the keys it
-- says differ (as a set), and the lines it printed
local function against(root, class, names)
  local lines, real = {}, print
  print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
    lines[#lines + 1] = table.concat(t, "\t")
  end
  local ok, same = pcall(B.against, root, { class }, names)
  print = real
  if not ok then
    remove_trees()
    error(same, 0)
  end
  local differ = {}
  for _, l in ipairs(lines) do
    local key = l:match("^%S+ (.-): differs$")
    if key then differ[key] = true end
  end
  return same, differ, lines
end

-- the real table of an entry, from its "{" to its closing "}"
local DICT = "src/scripts/svo (actions dictionary)/Dictionary_of_actions_(affs-defs-misc).lua"
local f = assert(io.open(DICT, "r"))
local source = f:read("*a"):gsub("\r\n", "\n")
f:close()
local function entry_table(name)
  local head = "\n    " .. name .. " = "
  local s = source:find(head .. "{\n", 1, true)
  assert(s, "no entry " .. name)
  local body = source:match("^%b{}", s + #head)
  assert(body, "no closing brace for " .. name)
  return body
end

local function differences(other, name)
  local items = B.compare(base, other, name)
  local by = {}
  for _, item in ipairs(items or {}) do by[item.key] = item end
  return by, items
end

local function keys(by)
  local r = {}
  for k in pairs(by) do r[#r + 1] = k end
  table.sort(r)
  return table.concat(r, ", ")
end

local function contains(list, x)
  for _, v in ipairs(list) do if v == x then return true end end
  return false
end

-- ===== the model =====

do
  local d, found = base.describe("weakness")
  local f = found["weakness.herb.isadvisable"]
  check("weakness's herb isadvisable is described in full", f and not f.partial)
  check("its inputs are its own actions in flight and the affliction",
    f and table.concat(f.inputs, " ") == "act.weakness_aff act.weakness_gone act.weakness_herb affs.weakness",
    f and table.concat(f.inputs, " "))
  local trues = {}
  for _, c in ipairs(base.cubes(f)) do
    if c.result == "return true" then trues[#trues + 1] = c end
  end
  check("it is true in one set of states", #trues == 1, #trues)
  local t = trues[1]
  check("there, the affliction is tracked and none of its actions is in flight",
    t and table.concat(t.on, " ") == "affs.weakness" and #t.off == 3
      and contains(t.off, "act.weakness_aff") and contains(t.off, "act.weakness_gone")
      and contains(t.off, "act.weakness_herb"))
  local again = base.describe("weakness")
  local same = true
  for k, v in pairs(d) do if again[k] ~= v then same = false end end
  check("a second description of weakness is the same", same)
  check("the cure list is a field", d["weakness.herb"] == 'eatcure={"kelp","aurum"}', d["weakness.herb"])
end

-- the same whichever order the entries are described in, and an entry
-- described again after all the others ran is the same as it was: for
-- Infernal, and for Alchemist, whose extispicy keeps a flag in svo.ignore
local function order_check(class)
  local fwd, rev = B.new({ class = class }), B.new({ class = class })
  local names = fwd.entries()
  local a, b = {}, {}
  for i = 1, #names do for k, v in pairs(fwd.describe(names[i])) do a[k] = v end end
  for i = #names, 1, -1 do for k, v in pairs(rev.describe(names[i])) do b[k] = v end end
  local total, differ, first = 0, 0, nil
  for k, v in pairs(a) do
    total = total + 1
    if b[k] ~= v then differ = differ + 1 first = first or k end
  end
  for k in pairs(b) do if a[k] == nil then differ = differ + 1 first = first or k end end
  -- after every call there is, each handler still has the name it was
  -- connected under in its own place, which is what names it in a result
  fwd.reset()
  local handlers, unnamed = 0, {}
  for sig, s in fwd.w.env.pairs(fwd.svo.signals) do -- sees through the proxy
    if type(s) == "table" and s.handlers then
      if s.handlers.last ~= s.handler_names.last then unnamed[#unnamed + 1] = sig .. " (queues differ)" end
      for pos in pairs(s.handlers.data) do
        handlers = handlers + 1
        if (s.handler_names.data[pos] or "") == "" then unnamed[#unnamed + 1] = sig .. " " .. pos end
      end
    end
  end
  check(class .. ": every signal handler has its name beside it after all of them ran",
    handlers > 100 and #unnamed == 0, handlers .. " handlers; " .. table.concat(unnamed, ", "))
  check(class .. ": every entry is described the same in either order", differ == 0,
    differ .. " of " .. total .. ", such as " .. tostring(first))
  check(class .. ": the order check covered every entry", total > 2000, total)
  for _, name in ipairs({ names[1], names[#names] }) do
    local again = fwd.describe(name)
    local same, which = true, nil
    for k, v in pairs(again) do if a[k] ~= v then same = false which = which or k end end
    check(class .. ": " .. name .. " described again last is the same", same, which)
  end
end
order_check(CLASS)
order_check("Alchemist")

-- ===== rewrites that change nothing =====

do
  local by = differences(patched({ { "weakness",
    "return (affs.weakness and\n            not svo.doingaction('weakness')) or false",
    "if svo.doingaction('weakness') then return false end\n          return affs.weakness ~= nil" } }), "weakness")
  check("checking the in-flight guard first describes the same", next(by) == nil, keys(by))
end

do
  -- the whole entry as a constructor over its name, as a conversion writes
  -- it: the name through a closure, not spelled out
  local body = entry_table("weakness")
  local made = body:gsub("'weakness'", "name"):gsub("svo%.dict%.weakness", "svo.dict[name]")
    :gsub("affs%.weakness", "affs[name]")
  check("the constructor rewrite changed the text", made ~= body and not made:find("weakness", 1, true))
  local by = differences(patched({ { "weakness", "weakness = " .. body,
    "weakness = (function(name) return " .. made .. " end)('weakness')" } }), "weakness")
  check("weakness made by a constructor over its name describes the same", next(by) == nil, keys(by))
end

do
  local by = differences(patched({ { "deadening",
    "smokecure = {'elm', 'cinnabar'},",
    "smokecure = {'elm', 'cinnabar'}, oncompleted = function() svo.lostbal_smoke() svo.rmaff('deadening') "
      .. "sk.elm_smokepuff() end," } }), "deadening")
  check("two independent statements swapped describe the same", next(by) == nil, keys(by))
end

do
  local by = differences(patched({ { "weakness",
    "return (affs.weakness and\n            not svo.doingaction('weakness')) or false",
    "local ignored = conf.keepup and defc.speed\n          return (affs.weakness and\n            not svo.doingaction('weakness')) or false" } }), "weakness")
  check("a read whose value is ignored describes the same", next(by) == nil, keys(by))
end

-- ===== mistakes, and where they show =====

do
  -- the single-source plan's own check: drop one name from one unless list
  local by = differences(patched({ { "fillskullcap",
    "affs.paralysis or affs.transfixed) and not conf.serverside) or false",
    "affs.paralysis) and not conf.serverside) or false" } }), "fillskullcap")
  local key = "fillskullcap.physical.isadvisable"
  check("dropping transfixed from fillskullcap's list changes only its isadvisable",
    keys(by) == key, keys(by))
  local states = by[key] and by[key].states
  check("and says in which states", states and #states > 0, states and #states)
  local all_transfixed, all_flip = true, true
  for _, s in ipairs(states or {}) do
    if not contains(s.on, "affs.transfixed") then all_transfixed = false end
    if not (s.was == "return false" and s.now == "return true") then all_flip = false end
  end
  check("each of them has transfixed", all_transfixed)
  check("and in each, fillskullcap was held back and now isn't", all_flip)
end

do
  local by = differences(patched({ { "weakness",
    "return (affs.weakness and\n            not svo.doingaction('weakness')) or false",
    "return affs.weakness and true or false" } }), "weakness")
  local key = "weakness.herb.isadvisable"
  check("dropping weakness's in-flight guard changes only its isadvisable", keys(by) == key, keys(by))
  local ok, n = true, 0
  for _, s in ipairs(by[key] and by[key].states or {}) do
    n = n + 1
    local inflight = contains(s.on, "act.weakness_aff") or contains(s.on, "act.weakness_gone")
      or contains(s.on, "act.weakness_herb")
    if not (contains(s.on, "affs.weakness") and inflight and s.was == "return false" and s.now == "return true") then
      ok = false
    end
  end
  check("only where weakness is tracked and one of its actions is in flight", ok and n > 0, n)
end

do
  local by = differences(patched({ { "deadening",
    "smokecure = {'elm', 'cinnabar'},",
    "smokecure = {'elm', 'cinnabar'}, "
      .. 'onstart = function() send("smoke " .. pipes.valerian.id, conf.commandecho) end,' } }), "deadening")
  local item = by["deadening.smoke.onstart"]
  check("smoking the wrong pipe changes deadening's onstart", keys(by) == "deadening.smoke.onstart", keys(by))
  local s = item and item.states and item.states[1]
  check("it sends smoke 2 where it sent smoke 1",
    s and s.was:find("send smoke 1", 1, true) and s.now:find("send smoke 2", 1, true))
end

do
  local by = differences(patched({ { "weakness",
    "eatcure = {'kelp', 'aurum'},",
    "eatcure = {'kelp', 'aurum'},\n        oncompleted = function() svo.rmaff('weakness') svo.lostbal_salve() end," } }), "weakness")
  local item = by["weakness.herb.oncompleted"]
  check("taking salve balance for a herb cure changes only its oncompleted",
    keys(by) == "weakness.herb.oncompleted", keys(by))
  local s = item and item.states and item.states[1]
  check("it shows salve balance gone where herb balance was",
    s and s.was:find("bals.herb=false", 1, true) and s.now:find("bals.salve=false", 1, true))
end

do
  local by = differences(patched({ { "weakness",
    "eatcure = {'kelp', 'aurum'},", "eatcure = {'aurum', 'kelp'}," } }), "weakness")
  local item = by["weakness.herb"]
  check("a reordered cure list is a different field", item ~= nil, keys(by))
  check("shown as the two fields", item and item.was == 'eatcure={"kelp","aurum"}'
    and item.now == 'eatcure={"aurum","kelp"}' and item.states == nil)
  check("and changes how the herb is eaten", by["weakness.herb.onstart"] ~= nil, keys(by))
end

do
  local by = differences(patched({ { "weakness",
    "eatcure = {'kelp', 'aurum'},\n      },",
    "eatcure = {'kelp', 'aurum'},\n      },\n      gone = { oncompleted = function() svo.rmaff('weakness')"
      .. " svo.dict.unknownmental.gone.lost_level() end }," } }), "weakness")
  local key = "weakness.gone.oncompleted"
  check("counting down a hidden mental changes only weakness's gone", keys(by) == key, keys(by))
  local ok = true
  for _, s in ipairs(by[key] and by[key].states or {}) do
    if not contains(s.on, "affs.unknownmental") then ok = false end
  end
  check("and only where one is tracked", ok and by[key] and by[key].states and #by[key].states > 0)
end

do
  local by = differences(patched({ { "weakness",
    "eatcure = {'kelp', 'aurum'},",
    "eatcure = {'kelp', 'aurum'},\n        oncompleted = function() affs.weakness = nil svo.lostbal_herb() end," } }), "weakness")
  local item = by["weakness.herb.oncompleted"]
  check("clearing affs instead of calling rmaff is a difference", item ~= nil, keys(by))
  local s = item and item.states and item.states[1]
  check("the rmaff call is part of what differs",
    s and s.was:find('rmaff("weakness")', 1, true) and not s.now:find('rmaff("weakness")', 1, true))
end

do
  -- a mistake only an argument shows: darkshade is added from a line only
  -- if health dropped below the oldhp it is given
  local d = base.describe("darkshade")
  check("a function that takes an argument is described with each of B.ARGS",
    d["darkshade.aff.oncompleted(1)"] ~= nil and d["darkshade.aff.oncompleted(6000)"] ~= nil)
  check("one that takes none is not", d["darkshade.gone.oncompleted(1)"] == nil)
  local by = differences(patched({ { "darkshade",
    "(not oldhp or stats.currenthealth < oldhp)", "(not oldhp or stats.currenthealth > oldhp)" } }), "darkshade")
  check("a reversed oldhp check is caught only where there is an oldhp",
    -- (true) too: comparing a number with true raises either way, but the
    -- error names the two the other way round
    keys(by) == "darkshade.aff.oncompleted(1), darkshade.aff.oncompleted(3), darkshade.aff.oncompleted(6000), "
      .. "darkshade.aff.oncompleted(true)",
    keys(by))
  local s = by["darkshade.aff.oncompleted(6000)"] and by["darkshade.aff.oncompleted(6000)"].states
  check("with health below the oldhp, darkshade was added and now isn't",
    s and #s == 1 and s[1].was:find("addaffdict", 1, true) and not s[1].now:find("addaffdict", 1, true))
end

-- ===== what a call leaves behind =====

do
  -- svo.ignore is a plain table on svo, which no proxy sees: what is
  -- written there is part of the result, and is put back after each call
  local alch = B.new({ class = "Alchemist" })
  local d, found = alch.describe("extispicy")
  local line = d["extispicy.physical.norat"]
  check("extispicy's norat sets svo.ignore.extispicy", line and line:find("svo.ignore.extispicy=true", 1, true), line)
  local again = alch.describe("extispicy")
  check("and is described the same a second time", again["extispicy.physical.norat"] == line,
    again["extispicy.physical.norat"])
  -- in a defup it connects a handler to donedefup that clears the flag
  local ran = false
  for _, c in ipairs(found["extispicy.physical.norat"] and alch.cubes(found["extispicy.physical.norat"]) or {}) do
    if contains(c.on, "sys.deffing=true") and c.result:find('connect donedefup "donedefup ignore extispicy" => (', 1, true)
      and c.result:find("svo.ignore.extispicy=nil", 1, true) then
      ran = true
    end
  end
  check("in a defup, the donedefup handler it connects is run and clears the flag", ran)
end

do
  -- a new affliction record is described with what is set on it
  local d = base.describe("paradox")
  local line = d["paradox.aff.oncompleted"] or ""
  check("paradox's aff records the herb on its affl record",
    line:find("affl.paradox={", 1, true) and line:find('herb=""', 1, true), line)
end

do
  -- a timer a call leaves behind is run once, and what it does is part of
  -- the result
  local _, found = base.describe("blackout")
  local f = found["blackout.aff.oncompleted"]
  local ran = false
  for _, c in ipairs(f and base.cubes(f) or {}) do
    if c.result:find("timer 4.5 => (", 1, true) and c.result:find("addaffdict(@disrupt)", 1, true) then ran = true end
  end
  check("blackout's 4.5s timer is run and adds disrupt", ran)
  -- one level only: a timer that sets another is run, and the one it sets
  -- is listed, not run
  local loop = patched({ { "blackout", "tempTimer(4.5, function() if affs.blackout then",
    "tempTimer(4.5, function() local function again() send('again') tempTimer(1, again) end again() if affs.blackout then" } })
  local _, lf = loop.describe("blackout")
  local once, n = false, 0
  for _, c in ipairs(lf["blackout.aff.oncompleted"] and loop.cubes(lf["blackout.aff.oncompleted"]) or {}) do
    if c.result:find("timer 4.5 => (", 1, true) then
      n = n + 1
      local _, sends = c.result:gsub("again", "")
      if sends == 1 and c.result:find("timers 1", 1, true) then once = true end
    end
  end
  check("a timer that sets itself again runs once, and the next one is listed", n > 0 and once, n)
end

do
  -- the limb names a limb function is given
  local d = base.describe("unknowncrippledarm")
  local line = d['unknowncrippledarm.salve.fizzled("leftarm")']
  check("a function with a limb parameter is described with a limb name",
    line and line:find("addaffdict(@mangledleftarm)", 1, true), line)
  local d2 = base.describe("checkslows")
  check("and one whose parameter is which, with an affliction", d2['checkslows.aff.oncompleted("aeon")'] ~= nil)
  -- parry's limb is the name a parry command takes, with its space
  local d3 = base.describe("doparry")
  local parry = d3['doparry.physical.oncompleted("left arm")']
  check("doparry's oncompleted is described with a spaced limb name",
    parry and parry:find("left arm=true", 1, true), parry)
end

do
  -- blocking a signal handler is part of a call's result
  local by = differences(patched({ { "recklessness",
    "        signals.before_prompt_processing:block(svo.valid.check_recklessness)\n", "" } }), "recklessness")
  check("no longer blocking check_recklessness changes recklessness's onremoved",
    by["recklessness.onremoved"] ~= nil, keys(by))
end

do
  -- a handler is named as it was connected, not by what svof keeps the
  -- function as, so a second name for the function changes nothing
  local connected = "signals.before_prompt_processing:connect(valid.check_recklessness, 'check for recklessness')"
  local function with_main(new)
    return B.new({ class = CLASS, patch = function(name, src)
      if name ~= "valid_main" then return src end
      local a, b = src:find(connected, 1, true)
      assert(a and not src:find(connected, b + 1, true), "check_recklessness is not connected once")
      return src:sub(1, a - 1) .. new .. src:sub(b + 1)
    end })
  end
  local by = differences(with_main("svo.aaa_alias = valid.check_recklessness\n" .. connected), "recklessness")
  check("another name for a handler's function describes the same", next(by) == nil, keys(by))
  local line = base.describe("recklessness")["recklessness.onremoved"] or ""
  check("the handler is given by the name it was connected under",
    line:find('block before_prompt_processing "check for recklessness"', 1, true), line)
  -- two handlers with no name put the names out of step with the handlers,
  -- and one after them must not be given another's: here 'one after' is
  -- where check_recklessness's name would be
  local off = with_main("signals.before_prompt_processing:connect(function() end)\n"
    .. "signals.before_prompt_processing:connect(function() end)\n" .. connected
    .. "\nsignals.before_prompt_processing:connect(function() end, 'one after')")
  line = off.describe("recklessness")["recklessness.onremoved"] or ""
  check("a handler whose name can't be told is fn, not another's name",
    line:find("block before_prompt_processing fn", 1, true), line)
end

do
  -- install's handlers have names too, and one never connected to a signal
  -- has nothing to block there
  local function blocking(what)
    local blocks = "        signals.before_prompt_processing:block(svo.valid.check_recklessness)\n"
    return patched({ { "recklessness", blocks, blocks .. "        " .. what .. "\n" } })
  end
  local line = blocking("signals.gmcpcharitemslist:block(svo.install.checkinvgmcp)")
    .describe("recklessness")["recklessness.onremoved"] or ""
  check("a handler kept in svo.install is given by name",
    line:find('block gmcpcharitemslist "checkinvgmcp"', 1, true), line)
  for _, f in ipairs({ "block", "unblock", "disconnect" }) do
    local by = differences(blocking("signals.newroom:" .. f .. "(svo.valid.check_recklessness)"), "recklessness")
    check(f .. " on a signal the handler isn't connected to describes the same", next(by) == nil, keys(by))
  end
end

-- a mutated copy of the source, compared with this one by B.against: each
-- mistake is reported where it is, and nothing else differs
do
  local root = mutated_tree({
    -- the disrupt blackout's timer adds, swapped for confusion
    { "blackout", "svo.addaffdict(svo.dict.disrupt) svo.make_gnomes_work()",
      "svo.addaffdict(svo.dict.confusion) svo.make_gnomes_work()" },
    -- rebounding left blocked by its blackout timer
    { "rebounding", "svo.dict.rebounding.blocked = false; svo.make_gnomes_work()",
      "svo.dict.rebounding.blocked = true; svo.make_gnomes_work()" },
    -- paradox's herb no longer kept on its record
    { "paradox", "svo.affl['paradox'].herb = herb\n", "" },
    -- the limb a fizzled salve names no longer found
    { "unknowncrippledarm", "if limb and svo.dict['mangled'..limb] then",
      "if limb and svo.dict['mangled'..limb..'x'] then" },
  })
  local same, differ = against(root, CLASS, { "blackout", "rebounding", "paradox", "unknowncrippledarm" })
  check("a mutated tree is not the same", not same)
  local want = { "blackout.aff.oncompleted", "rebounding.smoke.ontimeout", "paradox.aff.oncompleted",
    'unknowncrippledarm.salve.fizzled("leftarm")' }
  for _, key in ipairs(want) do check("the mutated tree differs in " .. key, differ[key], keys(differ)) end
  local stray = {}
  for key in pairs(differ) do
    if not (key:find("^blackout%.aff%.oncompleted") or key:find("^rebounding%.smoke%.ontimeout")
      or key:find("^paradox%.aff%.oncompleted") or key:find("^unknowncrippledarm%.salve%.fizzled")) then
      stray[#stray + 1] = key
    end
  end
  table.sort(stray)
  check("and nowhere else", #stray == 0, table.concat(stray, ", "))

  local aroot = mutated_tree({ { "extispicy", "          svo.ignore.extispicy = true\n", "" } })
  local asame, adiffer = against(aroot, "Alchemist", { "extispicy" })
  check("extispicy no longer setting svo.ignore is caught", not asame and adiffer["extispicy.physical.norat"],
    keys(adiffer))
end

do
  -- matches that rest on a partial description are counted apart
  local _, _, lines = against("./", CLASS, { "touchtree" })
  local summary = lines[#lines] or ""
  local part = tonumber(summary:match("^%d+ the same %((%d+) only in part%)"))
  check("the summary counts the descriptions that match only in part", part and part > 0, summary)
end

-- ===== the rest =====

do
  local d, found = base.describe("touchtree")
  local f = found["touchtree.misc.empty"]
  check("a function with too many inputs says it is partial",
    f and f.partial and d["touchtree.misc.empty"]:sub(1, 8) == "partial ")
  local again = base.describe("touchtree")
  check("and a partial description is the same on a second run",
    again["touchtree.misc.empty"] == d["touchtree.misc.empty"])
end

do
  -- B.against prints; keep it quiet and look at what it returns
  local real = print
  print = function() end
  local ok, unknown = B.against("./", { CLASS }, { "weakness", "deadening", "fillskullcap" })
  local ok2, unknown2 = B.against("./", { CLASS }, { "weakness", "nosuchentry" })
  print = real
  check("this tree against itself finds nothing", ok and #unknown == 0)
  check("a known name is not reported unknown", #unknown == 0 and #unknown2 == 1)
  check("a name in neither tree is reported unknown", ok2 and unknown2[1] == "nosuchentry")
end

check("an entry svof doesn't have compares as nil", B.compare(base, base, "nosuchentry") == nil)

remove_trees()

print(string.format("%d checks, %d failures", checks, failures))
if failures > 0 then print("FAILED") os.exit(1) end
print("ALL PASS")
