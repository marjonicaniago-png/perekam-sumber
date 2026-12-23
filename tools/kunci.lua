-- ============================================================
-- Mesin pengunci berlapis (clean, TANPA lisensi)
-- Lapisan: acak teks kode asli -> sandi -> mesin VM -> base91 -> bungkus luar (sandi+base91)
-- Penangkal: frida + debugger (andal saja), peringatan suara lalu berhenti
-- Dipakai di texlua (uji) maupun di HP (plugin Jieshuo). Lua 5.3 / AndroLua+.
-- ============================================================
local M = {}

local floor = math.floor
local function rb() return math.random(0, 255) end

-- ---------- byte helpers ----------
local function strBytes(s)
  local t = {}
  for i = 1, #s do t[i] = s:byte(i) end
  return t
end
local function bytesStr(t)
  local parts, buf = {}, {}
  for n = 1, #t do
    buf[#buf+1] = t[n]
    if #buf == 100 then parts[#parts+1] = string.char(table.unpack(buf)); buf = {} end
  end
  if #buf > 0 then parts[#parts+1] = string.char(table.unpack(buf)) end
  return table.concat(parts)
end

-- ---------- Base91 (hindari char 92; minimum 35 jadi tak ada 34) ----------
local function b91enc(bytes)
  local out, b, n = {}, 0, 0
  for i = 1, #bytes do
    b = b + bytes[i] * (2 ^ n); n = n + 8
    if n > 13 then
      local v = b % 8192
      if v > 88 then b = floor(b/8192); n = n-13
      else v = b % 16384; b = floor(b/16384); n = n-14 end
      local c1,c2 = (v%91)+35, floor(v/91)+35
      if c1>=92 then c1=c1+1 end
      if c2>=92 then c2=c2+1 end
      out[#out+1] = string.char(c1,c2)
    end
  end
  if n > 0 then
    local c1 = (b%91)+35; if c1>=92 then c1=c1+1 end
    out[#out+1] = string.char(c1)
    if n>7 or b>90 then
      local c2 = floor(b/91)+35; if c2>=92 then c2=c2+1 end
      out[#out+1] = string.char(c2)
    end
  end
  return table.concat(out)
end

-- ---------- RC4-additive ----------
local function rc4stream(key)
  local S = {}
  for i = 0, 255 do S[i] = i end
  local j = 0
  for i = 0, 255 do j = (j + S[i] + key[(i % #key) + 1]) % 256; S[i],S[j]=S[j],S[i] end
  local i2, j2 = 0, 0
  return function()
    i2 = (i2 + 1) % 256; j2 = (j2 + S[i2]) % 256; S[i2],S[j2]=S[j2],S[i2]
    return S[(S[i2] + S[j2]) % 256]
  end
end
local function cipher(bytes, key, enc)
  local ks = rc4stream(key)
  local out = {}
  for n = 1, #bytes do
    local k = ks()
    local c = enc and (bytes[n] + k) % 256 or (bytes[n] - k) % 256
    if c < 0 then c = c + 256 end
    out[n] = c
  end
  return out
end
local function newKey(len)
  local k = {}; for i = 1, len do k[i] = rb() end; return k
end
local function maskedKeyStr(key)
  local t = {}
  for i = 1, #key do t[i] = tostring((key[i] + i*7 + 13) % 256) end
  return table.concat(t, ",")
end

-- ---------- VM encode (byte stream -> instruksi) ----------
-- ops dipilih acak tiap build
local function pickOps()
  local used, ops = {}, {}
  local names = {"SETK","ADDK","JUNK","EADD","HALT"}
  for _, nm in ipairs(names) do
    local v
    repeat v = math.random(17, 240) until not used[v]
    used[v] = true; ops[nm] = v
  end
  return ops
end
local function vmEncode(bytes, ops)
  local out = {}
  local r0 = math.random(1, 255)
  out[#out+1] = ops.SETK; out[#out+1] = r0
  local pos, n = 1, #bytes
  while pos <= n do
    if math.random(1,6) == 1 then
      local jl = math.random(1,3)
      out[#out+1] = ops.JUNK; out[#out+1] = jl
      for _=1,jl do out[#out+1] = rb() end
    end
    if math.random(1,4) == 1 then
      local d = math.random(1,255)
      out[#out+1] = ops.ADDK; out[#out+1] = d
      r0 = (r0 + d) % 256
    end
    local clen = math.min(math.random(32,96), n - pos + 1)
    out[#out+1] = ops.EADD; out[#out+1] = clen
    for k = 1, clen do
      local b = bytes[pos + k - 1]
      local e = (b + r0 + k) % 256
      out[#out+1] = e; r0 = (r0 + e) % 256
    end
    pos = pos + clen
  end
  out[#out+1] = ops.HALT
  return out
end

-- ---------- poly-rename token q... ----------
local function renamer()
  local used = {}
  local chars = {"I","l","O","0","o"}
  return function(T)
    local map = {}
    return (T:gsub("%f[%w_]q%a[%w]*", function(tok)
      if not map[tok] then
        local s
        repeat
          s = "_"; for _=1,7 do s = s .. chars[math.random(#chars)] end
        until not used[s] and not map[s]
        used[s] = true; map[tok] = s
      end
      return map[tok]
    end))
  end
end
local rename = renamer()

local function putInto(T, mark, val)
  return (T:gsub(mark, function() return val end))
end

-- ============================================================
-- Lapisan 1: acak teks (string pooling) pada kode asli
-- Semua teks dalam kutip diganti pemanggil _P(n). Lewati arg import/require,
-- long-string [[..]], dan komentar.
-- ============================================================
function M.armorStrings(src)
  local pool = {}        -- daftar teks asli
  local out = {}
  local i, n = 1, #src
  local lastWord, prevNS = "", ""
  while i <= n do
    local c = src:sub(i,i)
    local c2 = src:sub(i,i+1)
    if c2 == "--" then
      local sB,eB,eq = src:find("^%-%-%[(=*)%[", i)
      if sB then
        local _, eT = src:find("%]"..eq.."%]", eB+1)
        local e = eT or n
        out[#out+1] = src:sub(i, e); i = e + 1
      else
        local nl = src:find("\n", i, true) or (n+1)
        out[#out+1] = src:sub(i, nl-1); i = nl
      end
      prevNS = ""
    elseif c == "[" and src:find("^%[(=*)%[", i) then
      local sB,eB,eq = src:find("^%[(=*)%[", i)
      local _, eT = src:find("%]"..eq.."%]", eB+1)
      local e = eT or n
      out[#out+1] = src:sub(i, e); i = e + 1
      lastWord = ""; prevNS = "]"
    elseif c == '"' or c == "'" then
      local q, k = c, i + 1
      while k <= n do
        local cc = src:sub(k,k)
        if cc == "\\" then k = k + 2
        elseif cc == q or cc == "\n" or cc == "\r" then break
        else k = k + 1 end
      end
      local raw = src:sub(i, math.min(k, n))
      -- hanya pool jika bukan arg import/require dan bukan key setelah '.'/':'
      local canPool = (lastWord ~= "import" and lastWord ~= "require" and prevNS ~= "." and prevNS ~= ":")
      local val = nil
      if canPool then
        local fn = load("return " .. raw)
        if fn then
          local okv, v = pcall(fn)
          if okv and type(v) == "string" then val = v end
        end
      end
      if val == nil then
        out[#out+1] = raw
      else
        pool[#pool+1] = val
        out[#out+1] = "_P(" .. tostring(#pool) .. ")"
      end
      i = math.min(k, n) + 1; lastWord = ""; prevNS = q
    elseif c:match("[%a_]") then
      local sW, eW = src:find("^[%w_]+", i)
      local w = src:sub(sW, eW)
      lastWord = w; prevNS = w:sub(-1)
      out[#out+1] = w; i = eW + 1
    elseif c:match("%s") then
      local sS, eS = src:find("^%s+", i)
      out[#out+1] = src:sub(sS, eS); i = eS + 1
    else
      lastWord = ""; prevNS = c; out[#out+1] = c; i = i + 1
    end
  end
  if #pool == 0 then return src, 0 end
  -- bungkus pool: tiap teks disandi ringan (xor-add berjalan) lalu base91, dibuka _P lazily
  local blob = {}
  for idx = 1, #pool do
    local s = pool[idx]
    local lb = #s
    blob[#blob+1] = floor(lb/256); blob[#blob+1] = lb % 256
    local st = (idx * 37 + 11) % 256
    for b = 1, lb do
      local v = s:byte(b)
      st = (st * 5 + 1 + b) % 256
      local e = (v + st) % 256
      blob[#blob+1] = e; st = (st + e) % 256
    end
  end
  local packed = b91enc(blob)
  -- header _P decoder (pakai token q..., nanti direname oleh pemanggil armor)
  local header = [[
local qPB="__POOLB91__"
local qPR,qPC=nil,{}
local function qPdec()
  local qb,qn,qp,qt={},0,-1,{}
  local qbv=0
  for qi=1,#qPB do local qc=qPB:byte(qi); if qc>92 then qc=qc-1 end; qc=qc-35
    if qp<0 then qp=qc else qp=qp+qc*91; qbv=qbv+qp*(2^qn)
      if (qp%8192)>88 then qn=qn+13 else qn=qn+14 end
      while qn>7 do qt[#qt+1]=qbv%256; qbv=math.floor(qbv/256); qn=qn-8 end; qp=-1 end
  end
  if qp>-1 then qt[#qt+1]=(qbv+qp*(2^qn))%256 end
  qPR=qt
end
function _P(qk)
  if qPC[qk] then return qPC[qk] end
  if not qPR then qPdec() end
  local qpos,qidx=1,0
  while qpos+1<=#qPR do
    qidx=qidx+1
    local qlen=qPR[qpos]*256+qPR[qpos+1]; qpos=qpos+2
    if qidx==qk then
      local qst=(qk*37+11)%256; local qo={}
      for qb=1,qlen do local qe=qPR[qpos+qb-1]; qst=(qst*5+1+qb)%256; local qv=(qe-qst)%256; if qv<0 then qv=qv+256 end; qst=(qst+qe)%256; qo[qb]=string.char(qv) end
      local qs=table.concat(qo); qPC[qk]=qs; return qs
    end
    qpos=qpos+qlen
  end
  return ""
end
]]
  header = putInto(header, "__POOLB91__", packed)
  return header .. table.concat(out), #pool
end

-- ============================================================
-- Lapisan dalam (loader1): anti-debug + base91 + VM + sandi -> load(inner)
-- ============================================================
local function buildInner(innerSrc)
  local K1 = newKey(24)
  local c1 = cipher(strBytes(innerSrc), K1, true)
  local ops = pickOps()
  local vm = vmEncode(c1, ops)
  local payload = b91enc(vm)

  local T = [[
local qWARN="Keamanan: plugin dihentikan karena terdeteksi alat pembongkar."
local qbad=false
pcall(function()
  if debug and type(debug.sethook)=="function" then pcall(debug.sethook) end
  local qf=io and io.open and io.open("/proc/self/maps","r")
  if qf then local qs=string.lower(qf:read("*a") or ""); qf:close()
    if qs:find("frida-agent",1,true) or qs:find("frida-gadget",1,true) then qbad=true end
  end
  if not qbad then
    local qok,qd=pcall(function() local qD=luajava.bindClass("android.os.Debug"); return qD.isDebuggerConnected() or qD.waitingForDebugger() end)
    if qok and qd then qbad=true end
  end
end)
if qbad then if service and service.speak then pcall(function() service.speak(qWARN) end) end return end
local qCN="=perekam"
pcall(function() local qg=debug and debug.getinfo; if qg then local qx=qg(1,"S"); if qx and qx.source then qCN=tostring(qx.source) end end end)
local qMK={__K1__}
local qKEY={}
for qi=1,#qMK do local qv=(qMK[qi]-qi*7-13)%256; if qv<0 then qv=qv+256 end; qKEY[qi]=qv end
local qPAY="__PAY1__"
local qVM={}
do
  local qbv,qbn,qbp=0,0,-1
  for qi=1,#qPAY do local qc=qPAY:byte(qi); if qc>92 then qc=qc-1 end; qc=qc-35
    if qbp<0 then qbp=qc else qbp=qbp+qc*91; qbv=qbv+qbp*(2^qbn)
      if (qbp%8192)>88 then qbn=qbn+13 else qbn=qbn+14 end
      while qbn>7 do qVM[#qVM+1]=qbv%256; qbv=math.floor(qbv/256); qbn=qbn-8 end; qbp=-1 end
  end
  if qbp>-1 then qVM[#qVM+1]=(qbv+qbp*(2^qbn))%256 end
end
local qC={}
do
  local qpc,qn,qr0=1,#qVM,0
  while qpc<=qn do
    local qop=qVM[qpc]; qpc=qpc+1
    if qop==__SETK__ then qr0=qVM[qpc]; qpc=qpc+1
    elseif qop==__ADDK__ then qr0=(qr0+qVM[qpc])%256; qpc=qpc+1
    elseif qop==__JUNK__ then qpc=qpc+1+qVM[qpc]
    elseif qop==__EADD__ then
      local ql=qVM[qpc]; qpc=qpc+1
      for qk=1,ql do local qe=qVM[qpc]; qpc=qpc+1; local qb=(qe-qr0-qk)%256; if qb<0 then qb=qb+256 end; qr0=(qr0+qe)%256; qC[#qC+1]=qb end
    elseif qop==__HALT__ then break
    else break end
  end
end
local qSRC
do
  local qS={}
  for qi=0,255 do qS[qi]=qi end
  local qj=0
  for qi=0,255 do qj=(qj+qS[qi]+qKEY[(qi%#qKEY)+1])%256; qS[qi],qS[qj]=qS[qj],qS[qi] end
  local qi,qj2=0,0
  local qch,qup=string.char, table.unpack or unpack
  local qparts,qbuf={},{}
  for qn2=1,#qC do
    qi=(qi+1)%256; qj2=(qj2+qS[qi])%256; qS[qi],qS[qj2]=qS[qj2],qS[qi]
    local qk=qS[(qS[qi]+qS[qj2])%256]
    local qv=(qC[qn2]-qk)%256; if qv<0 then qv=qv+256 end
    qbuf[#qbuf+1]=qv
    if #qbuf==100 then qparts[#qparts+1]=qch(qup(qbuf,1,100)); qbuf={} end
  end
  if #qbuf>0 then qparts[#qparts+1]=qch(qup(qbuf,1,#qbuf)) end
  qSRC=table.concat(qparts)
end
local qLD=loadstring or load
local qFN=qLD(qSRC,qCN)
qC=nil; qVM=nil; qSRC=nil; qPAY=nil
if qFN then return qFN(...) end
]]
  T = rename(T)
  T = putInto(T, "__SETK__", tostring(ops.SETK))
  T = putInto(T, "__ADDK__", tostring(ops.ADDK))
  T = putInto(T, "__JUNK__", tostring(ops.JUNK))
  T = putInto(T, "__EADD__", tostring(ops.EADD))
  T = putInto(T, "__HALT__", tostring(ops.HALT))
  T = putInto(T, "__K1__", maskedKeyStr(K1))
  T = putInto(T, "__PAY1__", payload)
  return T
end

-- ============================================================
-- Lapisan luar: sandi + base91 -> load(loader1)
-- ============================================================
local function buildOuter(loader1Src)
  local K2 = newKey(24)
  local c2 = cipher(strBytes(loader1Src), K2, true)
  local payload = b91enc(c2)
  local T = [[
local qCN="=perekam"
pcall(function() local qg=debug and debug.getinfo; if qg then local qx=qg(1,"S"); if qx and qx.source then qCN=tostring(qx.source) end end end)
local qMK={__K2__}
local qKEY={}
for qi=1,#qMK do local qv=(qMK[qi]-qi*7-13)%256; if qv<0 then qv=qv+256 end; qKEY[qi]=qv end
local qPAY="__PAY2__"
local qRAW={}
do
  local qbv,qbn,qbp=0,0,-1
  for qi=1,#qPAY do local qc=qPAY:byte(qi); if qc>92 then qc=qc-1 end; qc=qc-35
    if qbp<0 then qbp=qc else qbp=qbp+qc*91; qbv=qbv+qbp*(2^qbn)
      if (qbp%8192)>88 then qbn=qbn+13 else qbn=qbn+14 end
      while qbn>7 do qRAW[#qRAW+1]=qbv%256; qbv=math.floor(qbv/256); qbn=qbn-8 end; qbp=-1 end
  end
  if qbp>-1 then qRAW[#qRAW+1]=(qbv+qbp*(2^qbn))%256 end
end
local qSRC
do
  local qS={}
  for qi=0,255 do qS[qi]=qi end
  local qj=0
  for qi=0,255 do qj=(qj+qS[qi]+qKEY[(qi%#qKEY)+1])%256; qS[qi],qS[qj]=qS[qj],qS[qi] end
  local qi,qj2=0,0
  local qch,qup=string.char, table.unpack or unpack
  local qparts,qbuf={},{}
  for qn2=1,#qRAW do
    qi=(qi+1)%256; qj2=(qj2+qS[qi])%256; qS[qi],qS[qj2]=qS[qj2],qS[qi]
    local qk=qS[(qS[qi]+qS[qj2])%256]
    local qv=(qRAW[qn2]-qk)%256; if qv<0 then qv=qv+256 end
    qbuf[#qbuf+1]=qv
    if #qbuf==100 then qparts[#qparts+1]=qch(qup(qbuf,1,100)); qbuf={} end
  end
  if #qbuf>0 then qparts[#qparts+1]=qch(qup(qbuf,1,#qbuf)) end
  qSRC=table.concat(qparts)
end
local qLD=loadstring or load
local qFN=qLD(qSRC,qCN)
qRAW=nil; qSRC=nil; qPAY=nil
if qFN then return qFN(...) end
]]
  T = rename(T)
  T = putInto(T, "__K2__", maskedKeyStr(K2))
  T = putInto(T, "__PAY2__", payload)
  return T
end

-- ============================================================
-- API utama
-- ============================================================
function M.lock(src, doArmor)
  if src:sub(1,3) == "\239\187\191" then src = src:sub(4) end
  src = src:gsub("^#![^\r\n]*[\r\n]+", "")
  -- Pertahankan blok komentar paling atas sebagai penanda terbaca.
  -- Pemeriksa update sebagian plugin mencari nama plugin di dalam file,
  -- padahal isi terkunci menyembunyikan semua teks. Komentar di atas aman.
  local baris = {}
  for line in (src .. "\n"):gmatch("([^\n]*)\n") do
    local t = line:gsub("\r$", "")
    if t:match("^%s*%-%-") or t:match("^%s*$") then baris[#baris+1] = t else break end
  end
  local header = #baris > 0 and (table.concat(baris, "\n") .. "\n") or ""
  local npool = 0
  local inner = src
  if doArmor then inner, npool = M.armorStrings(src) end
  local loader1 = buildInner(inner)
  local outer = buildOuter(loader1)
  return header .. outer, { pool = npool, armored = inner }
end

return M
