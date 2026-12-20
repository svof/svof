--[[
Fails on any bare `dict.` or `dict[` reference in
`src/scripts/svo (actions dictionary)/Dictionary_of_actions_(affs-defs-misc).lua`.

Nothing defines a global `dict`: the file's locals alias svo.sys, svo.affs and
the rest, but not svo.dict. The aff handlers of unweavingbody and crescendo
both called svo.addaffdict(dict.<name>), so gaining either from a text trigger
or DIAGNOSE raised "attempt to index a nil value (global 'dict')" instead of
recording it. The GMCP Add path calls addaffdict directly and never saw it.

tools/test_counted_floor.lua runs those handlers, with the other counted ones.

Run: lua tools/test_bare_dict.lua
Exits 0 and prints "ALL PASS" on success, exits 1 and prints failures.
]]

local SRC = "src/scripts/svo (actions dictionary)/Dictionary_of_actions_(affs-defs-misc).lua"

local function read_file(path)
  local f, err = io.open(path, "r")
  if not f then error("cannot open " .. path .. ": " .. tostring(err)) end
  local data = f:read("*a")
  f:close()
  -- a Windows checkout may have CRLF; the anchors are written with LF
  return (data:gsub("\r\n", "\n"))
end

local source = read_file(SRC)

local checks, failures = 0, 0
local function check(desc, got, want)
  checks = checks + 1
  if got ~= want then
    failures = failures + 1
    print(string.format("FAIL %s: got %s, want %s", desc, tostring(got), tostring(want)))
  end
end

-- Any `dict.` or `dict[` not preceded by a dot or an identifier character
-- reads a global nothing defines.
local line_no = 0
local bare = 0
for line in (source .. "\n"):gmatch("([^\n]*)\n") do
  line_no = line_no + 1
  local code = line:gsub("%-%-.*$", "")
  if ("\n" .. code):find("[^%.%w_]dict[%.%[]") then
    bare = bare + 1
    print(string.format("bare dict reference at line %d: %s", line_no, line))
  end
end
check("bare dict references in the file", bare, 0)

print(string.format("%d checks, %d failures", checks, failures))
if failures > 0 then print("FAILED") os.exit(1) end
print("ALL PASS")
