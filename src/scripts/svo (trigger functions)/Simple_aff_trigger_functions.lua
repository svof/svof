-- Svof (c) 2011-2018 by Vadim Peretokin

-- Svof is licensed under a
-- Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International License.

-- You should have received a copy of the license along with this
-- work. If not, see <http://creativecommons.org/licenses/by-nc-sa/4.0/>.

svo = svo or {}; svo.loader = svo.loader or {}
svo.loader.valid_simple = function()

local conf, me = svo.conf, svo.me
local stats = svo.stats
local valid, actions = svo.valid, svo.actions
local lifevision = svo.lifevision

do
  -- Derived from the dictionary instead of listed here. An entry with an `aff`
  -- block is already what svo.vaff accepts as an affliction to add
  -- (Alias_functions.lua), and it is all this handler needs: checkaction
  -- force-adds actions[<name>_aff] out of that block, so the two lines below
  -- work for every entry that has one and for no entry that does not.
  --
  -- cantmorph no longer needs a haveskillset test of its own: svo.dict.cantmorph
  -- is created under that test, so the handler is generated exactly when the
  -- entry exists, by construction rather than by two tests agreeing. A class
  -- change empties svo.dict and reruns init, which rebuilds the dictionary
  -- before this loop runs. svo.valid itself is never cleared, so a handler
  -- generated under a previous class outlives its entry, as it did with the
  -- list.
  --
  -- The anti-illusion probes are the exception. Their aff block does not mean
  -- "you just got this", it means "you saw a symptom that is either this or an
  -- illusion", and oncompleted takes the real affliction's name - checkslows
  -- and checkwrithes index svo.affsp with it, so a bare call raises. They are
  -- driven by name from Main_trigger_functions instead. A closed set: it is
  -- svof's own illusion machinery, not a category Achaea adds to.
  local no_simple_handler = {
    checkanorexia   = true, checkasthma    = true, checkhypersomnia = true,
    checkimpatience = true, checkparalysis = true, checkslows       = true,
    checkstun       = true, checkwrithes   = true,
  }
  -- Public because the cure-line maps in Main_trigger_functions read it too:
  -- a probe's cure block is not a cure a herb or pipe line can claim.
  svo.anti_illusion_probes = no_simple_handler

  -- Anything that needs more than these two lines is written out below and
  -- overwrites what this generates, so the loop has to stay above them.
  --
  -- One optional argument is handed on to the entry's aff.oncompleted. stun's
  -- triggers already pass its duration (simplestun(.5), simplestun(2)), which
  -- this handler and the list before it threw away, so every stun was tracked
  -- as the 1 second its block defaults to. paradox takes its blocked herb the
  -- same way. An oncompleted that takes no parameter ignores it. Two claims
  -- in one paragraph keep the last argument, not a sum: the counted
  -- afflictions that add up are written out below.
  for name, entry in pairs(svo.dict) do
    if type(entry) == 'table' and type(entry.aff) == 'table'
      and not no_simple_handler[name] then
      valid['simple' .. name] = function (arg)
        svo.checkaction(svo.dict[name].aff, true)
        lifevision.add(actions[name .. '_aff'].p, nil, arg)
      end
    end
  end
end

svo.valid.simplehoisted = function(name)
  svo.assert(name)

  if (conf.autowrithe == 'white' and me.hoistlist[name]) or (conf.autowrithe == 'black' and not me.hoistlist[name]) then return end

  svo.checkaction(svo.dict.hoisted.aff, true)
  lifevision.add(actions.hoisted_aff.p)
end

-- The gain line is the one text path that means "you just got latched", so it
-- alone tells aff.oncompleted to take sip balance. DIAGNOSE adds through the
-- same action without it.
svo.valid.simplelatched = function ()
  svo.checkaction(svo.dict.latched.aff, true)
  lifevision.add(actions.latched_aff.p, nil, 'gained')
end

svo.valid.simpleprone = function ()
  svo.checkaction(svo.dict.prone.aff, true)
  lifevision.add(actions.prone_aff.p)

  if conf.paused and conf.hinderpausecolour then
    selectCurrentLine()
    fg(conf.hinderpausecolour)
    resetFormat()
    deselect()
  end
end

svo.valid.simplewebbed = function ()
  svo.checkaction(svo.dict.webbed.aff, true)
  lifevision.add(actions.webbed_aff.p)

  if conf.paused and conf.hinderpausecolour then
    selectCurrentLine()
    fg(conf.hinderpausecolour)
    resetFormat()
    deselect()
  end
end

svo.valid.simpleblackout = function()
  svo.checkaction(svo.dict.blackout.aff, true)
  -- add it first, before others - so stun checking doesn't delay blackout
  lifevision.addcust(actions.blackout_aff.p, 1)
end

svo.valid.simplebleeding = function (amount)
  if not conf.preclot then return end

  svo.checkaction(svo.dict.bleeding.aff, true)
  if lifevision.l.bleeding_aff then
    lifevision.add(actions.bleeding_aff.p, nil, svo.dict.bleeding.count + (amount or 200) + (lifevision.l.bleeding_aff.arg or 0))
  else
    lifevision.add(actions.bleeding_aff.p, nil, svo.dict.bleeding.count + (amount or 200))
  end
end

svo.valid.simplelovers = function (name)
  svo.assert(name)

  if (conf.autoreject == 'white' and me.lustlist[name]) or (conf.autoreject == 'black' and not me.lustlist[name]) then return end

  svo.checkaction(svo.dict.lovers.aff, true)
  svo.dict.lovers.tempmap[#svo.dict.lovers.tempmap+1] = name -- hack to allow multiple names on ALLIES
  lifevision.add(actions.lovers_aff.p, nil)

  -- serverside picks up a lust itself, but not in blackout (Announce #5524)
  if svo.affs.blackout and svo.serverrejects() then
    svo.sendcuring("rejection assume " .. name)
  end
end

svo.valid.simpleunknowncrippledleg = function (number)
  svo.assert(not number or tonumber(number), "svo.valid.simpleunknowncrippledleg: how many affs do you want to add? Must be a number")

  svo.checkaction(svo.dict.unknowncrippledleg.aff, true)

  if lifevision.l.unknowncrippledleg_aff then
    lifevision.add(actions.unknowncrippledleg_aff.p, nil, (number or 1) + (lifevision.l.unknowncrippledleg_aff.arg or 1))
  else
    lifevision.add(actions.unknowncrippledleg_aff.p, nil, (number or 1))
  end
end

svo.valid.simpleunknowncrippledarm = function (number)
  svo.assert(not number or tonumber(number), "svo.valid.simpleunknowncrippledarm: how many affs do you want to add? Must be a number")

  svo.checkaction(svo.dict.unknowncrippledarm.aff, true)

  if lifevision.l.unknowncrippledarm_aff then
    lifevision.add(actions.unknowncrippledarm_aff.p, nil, (number or 1) + (lifevision.l.unknowncrippledarm_aff.arg or 1))
  else
    lifevision.add(actions.unknowncrippledarm_aff.p, nil, (number or 1))
  end
end

svo.valid.simpleunknowncrippledlimb = function (number)
  svo.assert(not number or tonumber(number), "svo.valid.simpleunknowncrippledlimb: how many affs do you want to add? Must be a number")

  svo.checkaction(svo.dict.unknowncrippledlimb.aff, true)

  if lifevision.l.unknowncrippledlimb_aff then
    lifevision.add(actions.unknowncrippledlimb_aff.p, nil, (number or 1) +(lifevision.l.unknowncrippledlimb_aff.arg or 1))
  else
    lifevision.add(actions.unknowncrippledlimb_aff.p, nil, (number or 1))
  end
end

svo.valid.simpleunknownany = function (number)
  svo.assert(not number or tonumber(number), "svo.valid.simpleunknownany: how many affs do you want to add? Must be a number")
  if number then svo.assert(number > 0, "svo.valid.simpleunknownany: number must be positive") end

  svo.checkaction(svo.dict.unknownany.aff, true)
  if lifevision.l.unknownany_aff then
    lifevision.add(actions.unknownany_aff.p, nil, (number or 1) +(lifevision.l.unknownany_aff.arg or 1))
  else
    lifevision.add(actions.unknownany_aff.p, nil, (number or 1))
  end

  -- to check if we got reckless!
  if stats.currenthealth ~= stats.maxhealth then
    svo.dict.unknownany.reckhp = true end
  if stats.currentmana ~= stats.maxmana then
    svo.dict.unknownany.reckmana = true end
end

svo.valid.simpleunknownmental = function (number)
  svo.assert(not number or tonumber(number), "svo.valid.simpleunknownany: how many affs do you want to add? Must be a number")
  if number then svo.assert(number > 0, "svo.valid.simpleunknownmental: number must be positive") end

  svo.checkaction(svo.dict.unknownmental.aff, true)
  if lifevision.l.unknownmental_aff then
    lifevision.add(actions.unknownmental_aff.p, nil, (number or 1) +(lifevision.l.unknownmental_aff.arg or 1))
  else
    lifevision.add(actions.unknownmental_aff.p, nil, (number or 1))
  end

  -- to check if we got reckless!
  if stats.currenthealth ~= stats.maxhealth then
    svo.dict.unknownmental.reckhp = true end
  if stats.currentmana ~= stats.maxmana then
    svo.dict.unknownmental.reckmana = true end
end

for _, affname in ipairs({'skullfractures', 'crackedribs', 'wristfractures', 'torntendons'}) do
  valid['simple'..affname] = function (number)
    svo.assert(not number or tonumber(number), "svo.valid.simple"..affname..": how many affs do you want to add? Must be a number")

    svo.checkaction(svo.dict[affname].aff, true)

    -- a level only when the caller gives one: the aff handler takes it as the
    -- level, and a hit's line can't say it, nor two hits in a paragraph
    lifevision.add(actions[affname..'_aff'].p, nil, number)
  end
end

-- Each line that sets you alight is catching fire again, a level each
-- (codepaste.add_burn), so two in one paragraph are two levels. The generated
-- handler kept one claim per paragraph, so the second line raised nothing.
-- A level given, as the generated handler took one, sets that level instead
valid.simpleablaze = function (level)
  svo.checkaction(svo.dict.ablaze.aff, true)

  if tonumber(level) then
    lifevision.add(actions.ablaze_aff.p, nil, level)
    return
  end

  local claim = lifevision.l.ablaze_aff
  local lines = (claim and claim.other_action == 'ignite' and claim.arg or 0) + 1
  lifevision.add(actions.ablaze_aff.p, 'ignite', lines)
end

-- historical API compatibility
svo.valid.proper_crippledleftleg = valid.simplecrippledrightleg
svo.valid.proper_crippledrightleg = valid.simplecrippledrightleg
svo.valid.proper_crippledrightarm = valid.simplecrippledrightarm
svo.valid.proper_crippledleftarm = valid.simplecrippledleftarm

if svo.haveskillset('aeonics') then
  valid.simpleage = function(value)
    svo.checkaction(svo.dict.age.happened, true)
    lifevision.add(actions.age_happened.p, nil, tonumber(value))
  end
end

end -- end of svo valid_simple loader

if svo.systemloaded then svo.loader.valid_simple() end