if not temp_name_list then return end

-- The deeds are free text, which could read like one of the lines above them. Put what
-- was read aside, so nothing more is added to it, until Stop getting (honors) saves it
ndb.honorsread, temp_name_list = temp_name_list, nil
