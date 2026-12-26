if ndb.honorsid then killTimer(ndb.honorsid) end

local pronoun = line:match("^(%w+)")

local function getGender()
  if pronoun == "He" or pronoun == "His" then return "male"
  elseif pronoun == "She" or pronoun == "Her" then return "female"
  elseif pronoun == "Fae" or pronoun == "Faes" then return "non-binary"
  end
end

temp_name_list, ndb.honorsread = {}, nil
temp_name_list[1] = {name = ndb.honorsname, city = "", city_rank = 0, dragon = 0,
  gender = getGender(), mark = "",
}
-- HONORS doesn't always show a house that the Achaea API reports, so with
-- the API on, the house is left alone unless the Housemate line names one
if not svo.conf.ndbapi then temp_name_list[1].guild = "" end

moveCursorEnd() -- make sure the cursor is at the current line

local foundname
local startline = getLineNumber()
for i = 1, 10 do -- word wrapping can mess it up, go so back a fair bit in case of small screen

  -- work backwards until the line with the name is located. A title of their own,
  -- "~ Bane of the Magister ~", sits under that line and can have the name in it too
  if not getCurrentLine():find("^%s*~.*~%s*$") and string.find(getCurrentLine(), "%f[%a]"..ndb.honorsname.."%f[%A]") then
    -- pick up the race as it is listed
    local race = getCurrentLine():match("%(male (.-)%)") or getCurrentLine():match("%(female (.-)%)") or 
    getCurrentLine():match("%(non-binary (.-)%)") or ""

    local occultist = race:match("Chaos .- resembling a (%a+)")
    if occultist then
      race = occultist
      temp_name_list[1].class = "occultist"
    end
    local sylvan = race:match("Viridian (%a+)")
    if sylvan then
      race = sylvan
      temp_name_list[1].class = "sylvan"
    end

    if ndb.isvalidrace(race) then
      temp_name_list[1].race = race:lower()
    elseif race:find("Dragon") then
      temp_name_list[1].dragon = 1
    end

    foundname = true
    break
  end
  if ndb.gaghonours then deleteLine() end
  moveCursor(0, startline-i)
end

-- failsafe for ndb update all messing up - in case we didn't find the name, don't capture any data
if not foundname then
  setTriggerStayOpen("Honors", 0)
  disableTrigger("Honors")
  local gaghonours = ndb.gaghonours
  ndb.honorsid, ndb.gaghonours = nil, nil

  raiseEvent("NameDB finished honors", temp_name_list[1].name, (gaghonours and "quiet" or "manual"))

  temp_name_list = nil
end

moveCursorEnd()