--[[
Test of what GMCP calls each affliction, svo.dict.sstosvoa.

The dictionary builds that map from its own entries: gmcp, else gamename, else
svof's name, and nothing for an entry marked gmcp = false. A wrong name loses
GMCP's Add, Remove and List without an error, and an affliction GMCP doesn't
report is refused unless it's marked. So this keeps every name, as the map
written by hand had them, and a new affliction has to be put in the list here
that says how svof takes it.

It runs svof's real loaders through tools/svof_world.lua, for every class.

Run: lua tools/test_gmcp_names.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local world = dofile("tools/svof_world.lua")

local checks, failures = 0, {}
local function eq(actual, expected, label)
  checks = checks + 1
  if actual ~= expected then
    failures[#failures + 1] = string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
  end
end

local function words(text) return (text:gsub("%s+", " "):gsub("^ ", "")) end

-- the same name in both
local SAME = words([[
  addiction aeon agoraphobia amnesia anorexia asthma blackout blistered bound calcifiedskull
  calcifiedtorso claustrophobia clumsiness concussion condemned confusion constricted
  crackedribs crescendo crushedthroat daeggerimpale damagedhead darkshade dazed dazzled deadening deepsleep
  degenerate dehydrated dementia depression deteriorate disloyalty dissonance dizziness earworm
  enmesh ensorcelled epilepsy fear flamefisted flushings frozen fulminated generosity guilt
  haemophilia hallucinations hatred healthleech heartseed hellsight horror hypersomnia
  hypochondria hypothermia impatience indifference inquisition internalbleeding itching justice laceratedthroat
  latched lethargy loneliness manaleech mangledhead masochism mildtrauma mindravaged mycalium
  numbedleftarm numbedrightarm paralysis paranoia parasite peace pinshot pressure prone
  pyramides pyre rebbies recklessness retribution revealed sandfever scalded selarnia
  sensitivity serioustrauma shadowmadness shivering shyness skullfractures slashedthroat
  slickness snared spiritburn stupidity stuttering tenderskin tension timeflux timeloop
  tonguetied torntendons unconsciousness unweavingbody unweavingmind unweavingspirit vertigo
  vinewreathed voyria webbed wristfractures]])
-- svof's name = GMCP's
local RENAMED = words([[
  ablaze=burning cadmus=cadmuscurse cholerichumour=temperedcholeric corrupted=corruption
  crippledleftarm=brokenleftarm crippledleftleg=brokenleftleg crippledrightarm=brokenrightarm
  crippledrightleg=brokenrightleg disrupt=disrupted galed=airfisted hamstring=hamstrung
  hecate=hecatecurse icing=icefisted illness=nausea impale=impaled inlove=lovers
  madness=whisperingmadness mangledleftarm=damagedleftarm mangledleftleg=damagedleftleg
  mangledrightarm=damagedrightarm mangledrightleg=damagedrightleg
  melancholichumour=temperedmelancholic mutilatedleftarm=mangledleftarm
  mutilatedleftleg=mangledleftleg mutilatedrightarm=mangledrightarm
  mutilatedrightleg=mangledrightleg ninkharsag=slimeobscure pacifism=pacified
  palpatar=palpatarfeed phlegmatichumour=temperedphlegmatic phlogistication=phlogisticated
  relapsing=scytherus rixil=weakenedmind roped=entangled sanguinehumour=temperedsanguine
  sleep=sleeping stain=demonstain swellskin=homunculusmercury transfixed=transfixation
  vitrification=vitrified voided=voidfisted weakness=weariness]])
-- svof takes none from GMCP: it never reports it, or svof reads it from the
-- defence feed
local UNREPORTED = words([[
  bleeding blindaff checkanorexia checkasthma checkhypersomnia checkimpatience checkparalysis
  checkslows checkstun checkwrithes deafaff hoisted insomnia latency lovers lullaby paradox
  parestoarms parestolegs retardation stun unknownany unknowncrippledarm unknowncrippledleg
  unknowncrippledlimb unknowncure unknownmental]])
local LEFT_OUT = words([[
  blindness bruisedribs conflagration deafness enlightenment entropy hindered
  insomnia isolation kaisurge lapsingconsciousness mindclamp penitence
  petrified scrambledbrains silver trueblind vitiated]])

local function joined(t) table.sort(t) return table.concat(t, " ") end

-- dict_setup stamps these on every table in svo.dict, the map included
local STAMPED = { name = true, sw = true }

local classes = {}
for class in pairs(world.new({ class = "Infernal" }).svo.knownskills) do classes[#classes + 1] = class end
table.sort(classes)
eq(#classes > 20, true, "every class is read")

for _, class in ipairs(classes) do
  local dict = world.new({ class = class }).svo.dict
  local of, same, renamed, left_out = {}, {}, {}, {}
  for gmcp, name in pairs(dict.sstosvoa) do
    if STAMPED[gmcp] then -- not a name
    elseif name == false then left_out[#left_out + 1] = gmcp
    else
      eq(of[name], nil, class .. ": one GMCP name for " .. name)
      of[name] = gmcp
      eq(dict.svotossa[name], gmcp, class .. ": " .. name .. " back to GMCP's name")
      eq(type(dict[name]), "table", class .. ": " .. gmcp .. " names an entry")
      if name == gmcp then same[#same + 1] = name else renamed[#renamed + 1] = name .. "=" .. gmcp end
    end
  end
  local unreported = {}
  for name, entry in pairs(dict) do
    if type(entry) == "table" and type(entry.aff) == "table" then
      if not of[name] then unreported[#unreported + 1] = name end
      -- says nothing the entry doesn't already
      eq(entry.gmcp == (entry.gamename or name), false, class .. ": " .. name .. "'s gmcp is needed")
    end
  end
  eq(joined(same), SAME, class .. ": the names that are the same")
  eq(joined(renamed), RENAMED, class .. ": the names that differ")
  -- only a Druid or a Sentinel has cantmorph
  local expected = dict.cantmorph and UNREPORTED:gsub("blindaff ", "blindaff cantmorph ") or UNREPORTED
  eq(joined(unreported), expected, class .. ": the afflictions svof takes none from GMCP for")
  eq(joined(left_out), LEFT_OUT, class .. ": the names left out on purpose")
end

do -- a reinstall runs the loader on the dictionary it finds, which can hold a
   -- player's own affliction, and maps nothing in it again
  local svo = world.new().svo
  svo.dict.testkelpy = { aff = {} }
  svo.loader.dict()
  eq(type(svo.dict.testkelpy), "table", "the dictionary is kept")
  eq(svo.dict.sstosvoa.testkelpy, nil, "an entry put in a kept dictionary isn't mapped")
end

print(string.format("%d checks, %d failures", checks, #failures))
if #failures > 0 then
  for i = 1, math.min(#failures, 30) do print("FAIL: " .. failures[i]) end
  os.exit(1)
end
print("ALL PASS")
