-- catches newbies who switch cities or suicide, contributed by Adet

local names = {}
local alldata = db:fetch(ndb.db.people, db:eq(ndb.db.people.xp_rank, -2))

if #alldata >= 100 and not ndb.updateunranked then
  svo.echof("Are you really sure you want to check all unranked people? You've got %d names - this'll take a while. If yes, do this again.", #alldata)
  svo.showprompt()
  ndb.updateunranked = true
  return
end
ndb.updateunranked = nil

for _, person in pairs(alldata) do
  table.insert(names, person.name)
end

local temp_name_list = {}
for i = 1, #names do 
  temp_name_list[#temp_name_list+1] = {name = names[i], xp_rank = -1}
end

db:merge_unique(ndb.db.people, temp_name_list)
-- the names it reset count as seen, so the honors queue takes them along with
-- the people seen this session, and not every other name never honored
if ndb.api then
  for i = 1, #names do ndb.api.seen[names[i]] = true end
end
raiseEvent("NameDB got new data")