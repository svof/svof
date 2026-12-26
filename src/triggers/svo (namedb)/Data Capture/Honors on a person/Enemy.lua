if not temp_name_list then return end

-- "He is an enemy of your city, House, and Order.", naming only the ones they're an
-- enemy of. Someone who isn't an enemy has no such line, and their flags are left to
-- the enemy lists and ndb set
for word in matches[2]:lower():gmatch("%a+") do
  if word == "city" or word == "house" or word == "order" then
    temp_name_list[1][word.."enemy"] = 1
  end
end
