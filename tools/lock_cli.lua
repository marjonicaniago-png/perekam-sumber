-- Driver pengunci: lua5.3 tools/lock_cli.lua src/perekam.lua dist/main.lua dist/versi.txt
math.randomseed(os.time())
local M = dofile("tools/kunci.lua")
local src = assert(io.open(arg[1],"r")):read("*a")
local locked = M.lock(src, true)
local fo = assert(io.open(arg[2],"w")); fo:write(locked); fo:close()
local ver = src:match('local VERSI = "([^"]+)"') or "0"
if arg[3] then local fv=assert(io.open(arg[3],"w")); fv:write(ver); fv:close() end
print("terkunci " .. #locked .. " byte, versi " .. ver)
