if not temp_name_list then return end

-- "He was born on the 5th of Phaestian, 965 years after the fall of the
-- Seleucarian Empire." The pattern stops at "after", as the game can wrap the rest
temp_name_list[1].birth_day = tonumber(matches[2])
temp_name_list[1].birth_month = ndb.valid.months[matches[3]]
temp_name_list[1].birth_year = tonumber(matches[4])
temp_name_list[1].birth_hidden = 0