-- =====================================================
-- Perekam Suara Jieshuo versi 3.19
-- Buatan Bang Joni
-- Kritik dan saran: marjoni.rizki@gmail.com
--
-- Pengolah suara (pengolah.dex) diunduh otomatis dari:
-- github.com/marjonicaniago-png/pengolah-suara-jieshuo
--
-- Cara pakai:
-- 1. Jalankan plugin: langsung merekam dengan pengaturan tersimpan.
-- 2. Jalankan lagi saat merekam: muncul menu kontrol.
-- 3. Jalankan dua kali cepat (dalam 2 detik): rekaman yang baru
--    mulai dibatalkan, lalu pengaturan terbuka.
-- Rekaman disimpan di folder jieshuo/Rekaman
-- Pengaturan dan log di folder jieshuo/PerekamBangJoni
-- =====================================================

-- Jika fokus di kolom ketik, buka menu tool audio seperti sebelumnya
local okKolom, kolom = pcall(function() return node ~= nil and node.isEditable() end)
if okKolom and kolom then
  service.click({{"%Plugin/tool audio/menu"}})
  return true
end

require "import"
import "android.content.Context"
import "android.media.*"
import "android.media.audiofx.*"
import "android.os.*"
import "android.widget.*"
import "java.io.*"
import "java.nio.*"
import "java.util.*"
import "java.text.SimpleDateFormat"
import "java.net.URL"
import "dalvik.system.DexClassLoader"

local VERSI = "3.45"
local AKAR = "/storage/emulated/0/jieshuo"
local FOLDER_REKAMAN = AKAR .. "/Rekaman"
local FOLDER_DATA = AKAR .. "/PerekamBangJoni"
local FILE_SETELAN = FOLDER_DATA .. "/pengaturan.txt"
local FILE_STATUS = FOLDER_DATA .. "/sedang_merekam.txt"
local FILE_LOG = FOLDER_DATA .. "/log.txt"
local FILE_CADANGAN = FOLDER_DATA .. "/cadangan.aac"
local FILE_TES = FOLDER_DATA .. "/tes_sebelum.wav"
local FILE_TES_OLAH = FOLDER_DATA .. "/tes_sesudah.wav"
local NOMOR_PENGOLAH_MIN = 27
local FILE_MANUAL_DEX = FOLDER_DATA .. "/pengolah.dex"
local FILE_CEK = FOLDER_DATA .. "/pustaka_cek.txt"
local URL_RILIS = "https://github.com/marjonicaniago-png/pengolah-suara-jieshuo/releases/download/terbaru/"
local URL_DEX = URL_RILIS .. "pengolah.dex"
local URL_VERSI = URL_RILIS .. "versi.txt"
local URL_REPO = "https://raw.githubusercontent.com/marjonicaniago-png/pengolah-suara-jieshuo/main/plugin/"
local URL_PLUGIN = URL_REPO .. "main.lua"
local URL_VERSI_PLUGIN = URL_REPO .. "versi_plugin.txt"
local URL_PANDUAN = URL_REPO .. "panduan.txt"
local FILE_PANDUAN = FOLDER_DATA .. "/panduan.txt"
local FILE_TEMPAT = FOLDER_DATA .. "/tempat_kalibrasi.txt"
local JARAK_TEMPAT = 150 -- meter
local FILE_CEK_PLUGIN = FOLDER_DATA .. "/plugin_cek.txt"
local FILE_NOMOR = FOLDER_DATA .. "/nomor_rekaman.txt"
local FILE_LAPORAN = FOLDER_DATA .. "/laporan.txt"
local FILE_LEWATI = FOLDER_DATA .. "/rapi_lewati.txt"
local EMAIL_PEMBUAT = "marjoni.rizki@gmail.com"
local SAMPLE_RATE = 48000
local CHUNK = 2048
local MB = 1048576
local CTX = this or service

-- Status disimpan global supaya tetap ada saat plugin dijalankan lagi
REK = REK or { aktif = false }

local berhentiSimpan, bukaPengaturan, mulaiRekam, pilih
local tawarkanRapi, cariBelumRapi, rapikanSemua, cobaMikrofon, tawarkanBagikan, kirimBagikan

-- =====================================================
-- ALAT BANTU
-- =====================================================
local bicaraTTS = nil -- diisi di bagian suara pemberitahuan

local function bicara(teks)
  if bicaraTTS then
    local ok, hasil = pcall(bicaraTTS, teks)
    if ok and hasil then return end
  end
  REK.ttsTerakhir = nil
  pcall(function() service.asyncSpeak(teks) end)
end

local GETAR_MS, GETAR_AMP = 230, 255
local function aturGetar(s)
  local peta = { sedang = { 150, 160 }, kuat = { 230, 255 }, lebihkuat = { 450, 255 } }
  local m = peta[(s and s.getarKuat) or "kuat"] or peta.kuat
  GETAR_MS, GETAR_AMP = m[1], m[2]
end
local function getar()
  pcall(function()
    local v = service.getSystemService(Context.VIBRATOR_SERVICE)
    if not v or not v.hasVibrator() then return end
    -- Android 8+ pakai VibrationEffect agar bisa amplitudo penuh (lebih terasa)
    local ok = pcall(function()
      v.vibrate(VibrationEffect.createOneShot(GETAR_MS, GETAR_AMP))
    end)
    if not ok then pcall(function() v.vibrate(GETAR_MS) end) end
  end)
end

local function hapus(path)
  if path then pcall(function() File(path).delete() end) end
end

local function tulisTeks(path, isi, tambah)
  File(path).getParentFile().mkdirs()
  local w = OutputStreamWriter(FileOutputStream(path, tambah == true), "UTF-8")
  w.write(isi)
  w.close()
end

local function bacaTeks(path)
  local f = File(path)
  if not f.exists() then return nil end
  local br = BufferedReader(InputStreamReader(FileInputStream(f), "UTF-8"))
  local t = {}
  local baris = br.readLine()
  while baris do
    t[#t + 1] = tostring(baris)
    baris = br.readLine()
  end
  br.close()
  return table.concat(t, "\n")
end

local function bacaKunci(isi)
  local t = {}
  for baris in (isi or ""):gmatch("[^\n]+") do
    local k, v = baris:match("^([%w_]+)=(.*)$")
    if k then t[k] = v end
  end
  return t
end

local function waktuSekarang(pola)
  return tostring(SimpleDateFormat(pola, Locale.getDefault()).format(Date()))
end

local function catatLog(pesan)
  pcall(function()
    local f = File(FILE_LOG)
    if f.exists() and f.length() > 300000 then f.delete() end
    tulisTeks(FILE_LOG, waktuSekarang("dd-MM-yyyy HH:mm:ss") .. "  " .. tostring(pesan) .. "\n", true)
  end)
end

local function pesanSingkat(err)
  local s = tostring(err or "")
  s = s:gsub("^.-:%d+: ", "")
  s = s:match("^[^\n]*") or s
  if #s > 160 then s = s:sub(1, 160) end
  return s
end

local function gagal(judul, err)
  catatLog(judul .. ": " .. tostring(err))
  bicara(judul .. ". " .. pesanSingkat(err))
end

local function nanti(ms, fungsi)
  if not REK.handler then REK.handler = Handler(Looper.getMainLooper()) end
  REK.handler.postDelayed(Runnable{ run = function()
    local ok, err = pcall(fungsi)
    if not ok then gagal("Terjadi kesalahan", err) end
  end }, ms)
end

local function bulat(x)
  return math.tointeger(math.floor(x or 0)) or 0
end

local function formatDurasi(detik)
  detik = bulat(detik)
  local j = detik // 3600
  local m = (detik % 3600) // 60
  local d = detik % 60
  local t = {}
  if j > 0 then t[#t + 1] = j .. " jam" end
  if m > 0 then t[#t + 1] = m .. " menit" end
  if d > 0 or #t == 0 then t[#t + 1] = d .. " detik" end
  return table.concat(t, " ")
end

local function formatJam(detik)
  detik = bulat(detik)
  return string.format("%02d:%02d:%02d", detik // 3600, (detik % 3600) // 60, detik % 60)
end

local function formatUkuran(b)
  local s
  if b >= 1024 * MB then
    s = string.format("%.1f", b / (1024 * MB)) .. " GB"
  elseif b >= MB then
    s = string.format("%.1f", b / MB) .. " MB"
  else
    s = string.format("%.0f", b / 1024) .. " KB"
  end
  return (s:gsub("%.", ","))
end

local function salin(t)
  local h = {}
  for k, v in pairs(t) do h[k] = v end
  return h
end

-- =====================================================
-- PENGATURAN
-- =====================================================
local AWAL = {
  format = "m4a", kualitas = "tinggi", mik = "otomatis", mikSumber = "otomatis", saluran = "mono", batas = "0",
  ns = "1", agc = "0", agc2 = "0", aec = "0", peringatan = "1", telepon = "1", tawarKal = "0",
  bagikan = "0", suara = "1", bacakan = "1", pengingat = "0", nama = "0",
  -- Pengolah suara (awal = gaya Kajian di masjid)
  olah = "1", gaya = "kajian", bising = "sedang", dengung = "ringan", jelas = "sedang", bass = "-2",
  treble = "0", desis = "ringan", imbang = "0", ratakan = "1", penguat = "0", fade = "1",
  kunci = "otomatis", duamik = "0", perbarui = "1", kunciDb = "-42", dengar = "mati",
  kunciKuat = "halus", kunciTempat = "", jedaDengar = "3",
  jarakMasuk = "longgar", suaraOrang = "0", neuralRekam = "mati", air = "mati",
  -- Efek suara cantik (untuk nasyid/vokal; nilai 0-100 persen, diatur dengan slider)
  eqVok = "0", kompVok = "0", hangat = "0", chorus = "0",
  gJumlah = "0", gJeda = "0", gPanjang = "0", gUkuran = "0", gGelap = "0", gRendah = "0", gRapat = "0", gMod = "0", gLebar = "0",
  eJumlah = "0", eJarak = "0", ePantul = "0", eCerah = "0", ePingpong = "0",
  lebar = "0", langkahSlider = "2", presetCantik = "mati",
  skenario = "bebas", narasi = "mati", narasiMenu = "0", narasiGaya = "potong", latensiRendah = "0", modeSetelan = "lanjutan",
  -- Pembersih dalam (merapikan setelah rekam)
  rapi = "tanya", rapiKualitas = "sedang", rapiPindai = "1",
  rapiJelas = "mati", rapiRatakan = "1", neural = "mati", migJelas = "0",
  getarKuat = "kuat",
  -- Suara pemberitahuan
  ttsMesin = "com.google.android.tts", ttsMesinNama = "Google TTS", ttsSuara = "otomatis",
  ttsSuaraNama = "Otomatis, bahasa Indonesia", ttsCepat = "1.0", ttsNada = "1.0", ttsVolume = "1.0", ttsJalur = "media",
}
local URUTAN = { "format", "kualitas", "mik", "mikSumber", "saluran", "batas", "ns", "agc", "agc2", "aec",
  "peringatan", "telepon", "bagikan", "suara", "bacakan", "pengingat", "nama",
  "olah", "gaya", "bising", "dengung", "jelas", "bass", "treble", "desis", "imbang", "ratakan", "penguat", "fade",
  "kunci", "duamik", "perbarui", "kunciDb", "dengar", "jedaDengar", "kunciKuat", "kunciTempat",
  "jarakMasuk", "suaraOrang", "neuralRekam", "air",
  "eqVok", "kompVok", "hangat", "chorus",
  "gJumlah", "gJeda", "gPanjang", "gUkuran", "gGelap", "gRendah", "gRapat", "gMod", "gLebar",
  "eJumlah", "eJarak", "ePantul", "eCerah", "ePingpong",
  "lebar", "langkahSlider", "presetCantik",
  "narasi", "narasiMenu", "narasiGaya", "skenario", "latensiRendah", "tawarKal", "modeSetelan",
  "rapi", "rapiKualitas", "rapiPindai", "rapiJelas", "rapiRatakan", "neural", "migJelas", "getarKuat",
  "ttsMesin", "ttsMesinNama", "ttsSuara", "ttsSuaraNama", "ttsCepat", "ttsNada", "ttsVolume", "ttsJalur" }

-- Gaya suara siap pakai
local GAYA = {
  kajian = { bising = "sedang", dengung = "kuat", jelas = "kuat", bass = "-2", treble = "2", desis = "ringan", ratakan = "1", penguat = "0" },
  ruangan = { bising = "ringan", dengung = "ringan", jelas = "sedang", bass = "0", treble = "0", desis = "ringan", ratakan = "1", penguat = "0" },
  wawancara = { bising = "ringan", dengung = "ringan", jelas = "kuat", bass = "0", treble = "2", desis = "ringan", ratakan = "1", penguat = "0" },
  nasyid = { bising = "mati", dengung = "ringan", jelas = "mati", bass = "2", treble = "2", desis = "ringan", ratakan = "0", penguat = "0" },
}
local KUNCI_GAYA = { bising = true, dengung = true, jelas = true, bass = true, treble = true, desis = true, ratakan = true, penguat = true }

-- Skenario rekam: paket cepat yang menyetel sumber mik, pengunci, jarak, gema, dan gaya sekaligus.
-- Tiap skenario menyetel Gaya suara (tone), Preset efek (lewat field "efek"), dan tangkapan sekaligus.
-- Urutan terapan: GAYA dulu, lalu PRESET efek, lalu field skenario menimpa (khusus tempat ribut).
local SKENARIO = {
  kajian    = { gaya = "kajian",    mikSumber = "otomatis", kunci = "otomatis", kunciKuat = "sedang", jarakMasuk = "sedang",  air = "mati", suaraOrang = "1", saluran = "mono", efek = "mati" },
  wawancara = { gaya = "wawancara", mikSumber = "otomatis", kunci = "otomatis", kunciKuat = "halus",  jarakMasuk = "longgar", air = "mati", suaraOrang = "0", saluran = "mono", efek = "mati" },
  ruangan   = { gaya = "ruangan",   mikSumber = "otomatis", kunci = "mati",     jarakMasuk = "longgar", air = "mati", suaraOrang = "0", saluran = "stereo", efek = "vokaldekat" },
  tutorial  = { gaya = "wawancara", mikSumber = "hp",       kunci = "mati",     jarakMasuk = "longgar", aec = "0", air = "mati", suaraOrang = "0", narasi = "mati", efek = "mati" },
  tutorialnarasi = { gaya = "wawancara", mikSumber = "otomatis", kunci = "otomatis", kunciKuat = "halus", jarakMasuk = "sedang", aec = "1", air = "mati", suaraOrang = "0", narasi = "hidup", efek = "mati" },
  nasyid    = { gaya = "nasyid",    mikSumber = "otomatis", kunci = "mati",     jarakMasuk = "longgar", air = "mati", saluran = "stereo", narasi = "mati", efek = "mati" },
  nasyidmerdu = { gaya = "nasyid", mikSumber = "otomatis", kunci = "mati", jarakMasuk = "longgar", air = "mati", neuralRekam = "mati", saluran = "stereo", narasi = "mati", efek = "nasyidmerdu" },
  vokal     = { gaya = "nasyid", mikSumber = "otomatis", kunci = "mati", jarakMasuk = "longgar", air = "mati", saluran = "stereo", narasi = "mati", efek = "platvokal" },
  aula      = { gaya = "nasyid", mikSumber = "otomatis", kunci = "mati", jarakMasuk = "longgar", air = "mati", saluran = "stereo", narasi = "mati", efek = "aula" },
  masjidagung = { gaya = "nasyid", mikSumber = "otomatis", kunci = "mati", jarakMasuk = "longgar", air = "mati", saluran = "stereo", narasi = "mati", efek = "masjidagung" },
  panggung  = { gaya = "nasyid", mikSumber = "otomatis", kunci = "mati", jarakMasuk = "longgar", air = "mati", saluran = "stereo", narasi = "mati", efek = "panggung" },
  pasar     = { gaya = "wawancara", mikSumber = "otomatis", kunci = "dekat",  kunciKuat = "sedang", jarakMasuk = "dekat", air = "sedang", neuralRekam = "ringan", bising = "sedang", dengung = "ringan", suaraOrang = "1", saluran = "mono", efek = "mati" },
  bengkel   = { gaya = "wawancara", mikSumber = "otomatis", kunci = "dekat",  kunciKuat = "kuat",   jarakMasuk = "dekat", air = "mati", neuralRekam = "sedang", bising = "kuat", dengung = "kuat", suaraOrang = "1", saluran = "mono", efek = "mati" },
  jalanraya = { gaya = "wawancara", mikSumber = "otomatis", kunci = "sedang", kunciKuat = "sedang", jarakMasuk = "dekat", air = "mati", neuralRekam = "ringan", bising = "sedang", dengung = "kuat", suaraOrang = "1", saluran = "mono", efek = "mati" },
}

-- Preset efek suara cantik: menyetel semua slider sekaligus, dengan nilai acuan studio/akustik.
-- Panjang ekor (gPanjang) & jeda awal (gJeda) terpisah dari ukuran, meniru alat reverb mahal.
local EFEK_KUNCI = {
  eqVok = true, kompVok = true, hangat = true, chorus = true,
  gJumlah = true, gJeda = true, gPanjang = true, gUkuran = true, gGelap = true, gRendah = true, gRapat = true, gMod = true, gLebar = true,
  eJumlah = true, eJarak = true, ePantul = true, eCerah = true, ePingpong = true, lebar = true,
}
local PRESET = {
  mati = { eqVok = "0", kompVok = "0", hangat = "0", chorus = "0",
    gJumlah = "0", gJeda = "0", gPanjang = "0", gUkuran = "0", gGelap = "0", gRendah = "0", gRapat = "0", gMod = "0", gLebar = "0",
    eJumlah = "0", eJarak = "0", ePantul = "0", eCerah = "0", ePingpong = "0", lebar = "0" },
  vokaldekat = { eqVok = "25", kompVok = "25", hangat = "20", chorus = "0",
    gJumlah = "35", gJeda = "25", gPanjang = "25", gUkuran = "30", gGelap = "45", gRendah = "55", gRapat = "55", gMod = "15", gLebar = "20",
    eJumlah = "0", eJarak = "0", ePantul = "0", eCerah = "0", ePingpong = "0", lebar = "20" },
  platvokal = { eqVok = "40", kompVok = "30", hangat = "15", chorus = "0",
    gJumlah = "45", gJeda = "18", gPanjang = "42", gUkuran = "45", gGelap = "20", gRendah = "45", gRapat = "80", gMod = "10", gLebar = "25",
    eJumlah = "0", eJarak = "0", ePantul = "0", eCerah = "0", ePingpong = "0", lebar = "35" },
  aula = { eqVok = "25", kompVok = "20", hangat = "25", chorus = "0",
    gJumlah = "50", gJeda = "38", gPanjang = "62", gUkuran = "70", gGelap = "40", gRendah = "40", gRapat = "65", gMod = "35", gLebar = "40",
    eJumlah = "0", eJarak = "0", ePantul = "0", eCerah = "0", ePingpong = "0", lebar = "45" },
  masjidagung = { eqVok = "20", kompVok = "15", hangat = "30", chorus = "0",
    gJumlah = "55", gJeda = "55", gPanjang = "90", gUkuran = "95", gGelap = "60", gRendah = "50", gRapat = "70", gMod = "40", gLebar = "45",
    eJumlah = "18", eJarak = "60", ePantul = "20", eCerah = "15", ePingpong = "0", lebar = "55" },
  panggung = { eqVok = "30", kompVok = "30", hangat = "20", chorus = "10",
    gJumlah = "45", gJeda = "30", gPanjang = "45", gUkuran = "55", gGelap = "35", gRendah = "45", gRapat = "60", gMod = "25", gLebar = "35",
    eJumlah = "0", eJarak = "0", ePantul = "0", eCerah = "0", ePingpong = "0", lebar = "40" },
  nasyidmerdu = { eqVok = "35", kompVok = "30", hangat = "25", chorus = "35",
    gJumlah = "45", gJeda = "30", gPanjang = "52", gUkuran = "60", gGelap = "38", gRendah = "42", gRapat = "65", gMod = "30", gLebar = "35",
    eJumlah = "0", eJarak = "0", ePantul = "0", eCerah = "0", ePingpong = "0", lebar = "45" },
}

-- Ikon (emoji) per kunci/tombol. Ditaruh di TextView tersendiri di kiri, ditandai tak-penting untuk
-- aksesibilitas, jadi pembaca layar TIDAK membacanya. Hanya penanda cepat untuk mata (low vision).
local IKON = {
  bRekam = "⏺️", bMode = "🔀",
  skenario = "🎬", mik = "🎙️", mikSumber = "🎙️", saluran = "🎧", batas = "📦",
  gaya = "🎵", bass = "🎵", treble = "🎵", jelas = "✨", imbang = "⚖️",
  bising = "🔇", ns = "🔇", aec = "🌀", dengung = "🌊", desis = "🔉", suaraOrang = "🗣️",
  kunci = "🎯", kunciKuat = "🎯", neuralRekam = "🧠", air = "💧", narasi = "📢", narasiMenu = "📋", narasiGaya = "✂️",
  eqVok = "🎚️", kompVok = "📏", hangat = "🔥", chorus = "👥", lebar = "↔️", presetCantik = "🎛️",
  gJumlah = "🏛️", gJeda = "⏱️", gPanjang = "📏", gUkuran = "📐", gGelap = "🌙", gRendah = "🔻", gRapat = "🧱", gMod = "🌊", gLebar = "↔️",
  eJumlah = "🔊", eJarak = "↔️", ePantul = "🔁", eCerah = "✨", ePingpong = "🏓",
  bKalibrasi = "📐", bTempat = "📍",
  jarakMasuk = "📏", duamik = "🎙️",
  penguat = "🔊", agc = "🔊", agc2 = "🔊", ratakan = "📶", fade = "🎚️",
  format = "💾", kualitas = "⭐", dengar = "🎧", jedaDengar = "⏱️", latensiRendah = "⚡",
  tawarKal = "📐", bFormatHP = "💾",
  bagikan = "📤", nama = "🏷️", rapi = "🧹", rapiKualitas = "⭐", rapiPindai = "🔔",
  rapiJelas = "✨", rapiRatakan = "📶", neural = "🧠",
  suara = "🔔", bacakan = "🗣️", pengingat = "⏰", telepon = "📞", peringatan = "⚠️",
  getarKuat = "📳", bStatusFitur = "📊", perbarui = "🔄", bTentang = "ℹ️",
  bTes = "🆚", bSimpan = "✅", bAwal = "↩️", bTutup = "✖️",
}
local IKON_SEKSI = {
  ["Sumber Audio"] = "🎙️", ["Karakter Suara"] = "🎵", ["Pengendalian Kebisingan"] = "🔇",
  ["Jarak dan Arah"] = "📏", ["Dinamika Suara"] = "🔊", ["Perekaman"] = "⏺️",
  ["Efek: Preset dan Suara"] = "🎛️", ["Efek: Gaung atau Ruang"] = "🏛️", ["Efek: Gema atau Pantulan"] = "🔊",
  ["Hasil dan Berbagi"] = "📤", ["Profil dan Sistem"] = "⚙️",
}
local WARNA_SEKSI = {
  ["Sumber Audio"] = "#1E88E5", ["Karakter Suara"] = "#00897B", ["Pengendalian Kebisingan"] = "#F4511E",
  ["Jarak dan Arah"] = "#8E24AA", ["Dinamika Suara"] = "#43A047", ["Perekaman"] = "#E53935",
  ["Efek: Preset dan Suara"] = "#00838F", ["Efek: Gaung atau Ruang"] = "#5E35B1", ["Efek: Gema atau Pantulan"] = "#C62828",
  ["Hasil dan Berbagi"] = "#6D4C41", ["Profil dan Sistem"] = "#546E7A",
}

local TINGKAT = { mati = 0, ringan = 1, sedang = 2, kuat = 3 }
local TINGKAT2 = { mati = 0, ringan = 1, kuat = 2 }

local PILIHAN = {
  { kunci = "format", judul = "Format", nilai = { "m4a", "opus", "wav", "mp3" },
    label = { "M4A, paling umum", "Opus, kecil dan jernih", "WAV, tanpa kompres, paling jernih",
      "MP3, paling universal. Diubah sesudah rekam (perlu pengolah nomor 20)" } },
  { kunci = "kualitas", judul = "Kualitas", nilai = { "hemat", "normal", "tinggi" },
    label = { "Hemat", "Normal", "Tinggi" } },
  { kunci = "mik", judul = "Mikrofon", nilai = { "otomatis", "bawah", "atas", "mentah" },
    label = { "Otomatis, pakai mikrofon kabel atau USB jika tersambung", "Mikrofon bawah", "Mikrofon atas",
      "Mentah, tanpa olahan HP, paling alami" } },
  { kunci = "mikSumber", judul = "Sumber mikrofon", nilai = { "otomatis", "hp", "eksternal", "bluetooth" },
    label = { "Otomatis, eksternal jika terpasang", "Mik HP", "Mik eksternal, kabel atau USB nirkabel",
      "Mik Bluetooth, kualitas sempit, darurat saja" } },
  { kunci = "saluran", judul = "Saluran", nilai = { "mono", "stereo" },
    label = { "Mono", "Stereo" } },
  { kunci = "batas", judul = "Berhenti otomatis", nilai = { "0", "30", "60", "120", "180" },
    label = { "Mati", "30 menit", "1 jam", "2 jam", "3 jam" } },
  { kunci = "skenario", judul = "Skenario rekam", nilai = { "bebas", "kajian", "wawancara", "ruangan", "tutorial", "tutorialnarasi", "nasyid", "nasyidmerdu", "vokal", "aula", "masjidagung", "panggung", "pasar", "bengkel", "jalanraya" },
    label = { "Bebas, pakai setelan saya sendiri",
      "Kajian di masjid, satu mik, jamaah agak jauh tetap ditutup",
      "Wawancara atau tanya-jawab, suara dekat dan agak jauh sama-sama masuk",
      "Ruangan, rekaman ruang umum yang seimbang dengan sedikit ruang",
      "Tutorial dengan suara HP: TTS lewat speaker ikut terekam, gema HP tidak dilawan",
      "Tutorial narasi bersih: bacaan layar direkam sebagai suara TTS bersih, sebaiknya pakai earphone",
      "Nasyid atau musik, stereo, suara alami tanpa efek",
      "Nasyid merdu: stereo plus efek cantik lembut, gaung aula dan chorus",
      "Vokal plat, suara menonjol dan merdu untuk rekaman vokal",
      "Aula, kesan ruang megah dan lapang",
      "Masjid Agung, kesan sangat luas dan khusyuk",
      "Panggung, aula sedang untuk penampilan",
      "Pasar, tempat ramai: bising ditekan, fokus suara dekat",
      "Bengkel, mesin keras: peredam kuat, tahan ledakan suara",
      "Jalan raya, lalu lintas dan angin: potong rendah kuat, penguat otomatis dimatikan" } },
  { kunci = "gaya", judul = "Gaya suara", nilai = { "kajian", "ruangan", "wawancara", "nasyid", "sendiri" },
    label = { "Kajian di masjid", "Ceramah di ruangan kecil", "Wawancara atau rekaman dekat",
      "Nasyid atau musik, sebaiknya stereo", "Atur sendiri" } },
  { kunci = "bising", judul = "Penghilang bising cerdas", nilai = { "mati", "ringan", "sedang", "kuat" },
    label = { "Mati", "Ringan", "Sedang", "Kuat" } },
  { kunci = "dengung", judul = "Penyaring dengung dan angin", nilai = { "mati", "ringan", "kuat" },
    label = { "Mati", "Ringan", "Kuat, memotong gemuruh jalan lebih dalam" } },
  { kunci = "jelas", judul = "Penjernih suara", nilai = { "mati", "sedang", "kuat" },
    label = { "Mati", "Sedang, suara lebih terang", "Kuat, paling terang dan tegas" } },
  { kunci = "bass", judul = "Bass", nilai = { "-6", "-4", "-2", "0", "2", "4", "6" },
    label = { "Minus 6, jauh lebih ringan", "Minus 4", "Minus 2, sedikit lebih ringan", "0, normal",
      "Plus 2, sedikit lebih tebal", "Plus 4", "Plus 6, jauh lebih tebal" } },
  { kunci = "treble", judul = "Treble", nilai = { "-6", "-4", "-2", "0", "2", "4", "6" },
    label = { "Minus 6, jauh lebih lembut", "Minus 4", "Minus 2, sedikit lebih lembut", "0, normal",
      "Plus 2, sedikit lebih tajam", "Plus 4", "Plus 6, jauh lebih tajam" } },
  { kunci = "desis", judul = "Pengurang desis huruf s", nilai = { "mati", "ringan", "kuat" },
    label = { "Mati", "Ringan", "Kuat" } },
  { kunci = "imbang", judul = "Keseimbangan kiri-kanan, khusus stereo", nilai = { "-6", "-3", "0", "3", "6" },
    label = { "Kiri lebih keras 6", "Kiri lebih keras 3", "Tengah", "Kanan lebih keras 3", "Kanan lebih keras 6" } },
  { kunci = "penguat", judul = "Penguat suara digital", nilai = { "0", "3", "6", "9", "12" },
    label = { "0, mati", "Plus 3", "Plus 6", "Plus 9", "Plus 12" } },
  { kunci = "kunci", judul = "Pengunci suara dekat", nilai = { "mati", "otomatis", "jauh", "sedang", "dekat", "kalibrasi" },
    label = { "Mati", "Otomatis, menyesuaikan bising di setiap rekaman", "Jauh, sekitar 2 sampai 3 meter",
      "Sedang, sekitar 1 meter", "Dekat, sekitar 30 senti", "Kalibrasi sesuai tempat" } },
  { kunci = "kunciKuat", judul = "Kekuatan pengunci", nilai = { "halus", "sedang", "kuat" },
    label = { "Halus, suasana ruangan tetap samar terdengar", "Sedang", "Kuat, bising hilang hampir total" } },
  { kunci = "jarakMasuk", judul = "Jarak suara masuk", nilai = { "longgar", "sedang", "dekat", "sangatdekat" },
    label = { "Longgar, hampir semua suara masuk", "Sedang, suara dekat dan agak jauh masuk",
      "Dekat, hanya yang cukup dekat masuk", "Sangat dekat, hanya suara dekat dan keras, selebihnya ditutup" } },
  { kunci = "suaraOrang", judul = "Utamakan suara manusia", nilai = { "0", "1" },
    label = { "Mati", "Hidup, redam suara selain suara manusia seperti kipas dan deru" } },
  { kunci = "neuralRekam", judul = "Penyaring neural saat merekam", nilai = { "mati", "ringan", "sedang", "penuh" },
    label = { "Mati", "Ringan", "Sedang, buang air mengalir langsung saat merekam",
      "Penuh, paling bersih. Menambah sedikit jeda dan panas, hanya 48 kHz" } },
  { kunci = "air", judul = "Mode air atau kerumunan", nilai = { "mati", "ringan", "sedang", "penuh" },
    label = { "Mati", "Ringan, kurangi bising air atau kerumunan yang terus-menerus",
      "Sedang", "Penuh, paling kuat membuang air atau kerumunan. Suara bisa sedikit tipis, menambah sedikit jeda" } },
  { kunci = "narasi", judul = "Narasi TTS bersih otomatis", nilai = { "mati", "hidup" },
    label = { "Mati",
      "Hidup, bacaan layar Jieshuo direkam sebagai suara TTS bersih. Untuk tutorial, sebaiknya pakai earphone" } },
  { kunci = "narasiGaya", judul = "Gaya narasi", nilai = { "potong", "antre" },
    label = { "Potong, ikuti fokus terkini, paling responsif",
      "Antre, bacakan semua berurutan sampai habis" } },
  { kunci = "presetCantik", judul = "Preset efek", nilai = { "sendiri", "mati", "vokaldekat", "platvokal", "aula", "masjidagung", "panggung", "nasyidmerdu" },
    label = { "Atur sendiri", "Mati, tanpa efek", "Vokal dekat, ruang kecil yang intim dan jernih",
      "Plat vokal, terang dan menonjol", "Aula, megah dan lapang", "Masjid Agung, sangat luas dan khusyuk",
      "Panggung, aula sedang", "Nasyid merdu, vokal lembut berpadu gaung" } },
  { kunci = "langkahSlider", judul = "Langkah slider efek", nilai = { "1", "2", "5", "10" },
    label = { "1 persen, paling halus", "2 persen", "5 persen", "10 persen, paling cepat" } },
  { kunci = "dengar", judul = "Dengar langsung lewat earphone", nilai = { "mati", "pelan", "sedang", "keras" },
    label = { "Mati", "Pelan", "Sedang", "Keras" } },
  { kunci = "jedaDengar", judul = "Jeda dengar langsung",
    nilai = { "1", "2", "3", "4", "5", "6" },
    label = { "Tingkat 1, paling rendah", "Tingkat 2", "Tingkat 3, aman", "Tingkat 4",
              "Tingkat 5", "Tingkat 6, paling mulus" } },
  { kunci = "rapi", judul = "Rapikan setelah rekam", nilai = { "tanya", "otomatis", "jangan" },
    label = { "Tanya dulu setiap selesai", "Otomatis langsung dirapikan", "Jangan tawarkan" } },
  { kunci = "rapiKualitas", judul = "Kualitas hasil rapi", nilai = { "hemat", "sedang", "jernih" },
    label = { "Hemat, file paling kecil", "Sedang, bagus untuk ceramah", "Jernih, file sedikit lebih besar" } },
  { kunci = "rapiJelas", judul = "Kejelasan mik jepit saat merapikan", nilai = { "mati", "sedang", "kuat" },
    label = { "Mati, biarkan apa adanya, untuk mik HP", "Sedang, hanya kalau pakai mik jepit", "Kuat, hanya kalau pakai mik jepit" } },
  { kunci = "neural", judul = "Penyaring neural saat merapikan", nilai = { "mati", "ringan", "sedang", "penuh" },
    label = { "Mati", "Ringan", "Sedang, buang air mengalir dan deru lebar",
      "Penuh, paling bersih, tapi suara bisa sedikit tumpul. Hanya untuk rekaman 48 kHz" } },
  { kunci = "getarKuat", judul = "Kekuatan getar", nilai = { "sedang", "kuat", "lebihkuat" },
    label = { "Sedang", "Kuat", "Lebih kuat" } },
  { kunci = "ttsMesin", judul = "Mesin suara", dinamis = true },
  { kunci = "ttsSuara", judul = "Jenis suara", dinamis = true },
  { kunci = "ttsCepat", judul = "Kecepatan suara", nilai = { "0.6", "0.8", "1.0", "1.25", "1.5", "2.0" },
    label = { "Sangat lambat", "Lambat", "Normal", "Agak cepat", "Cepat", "Sangat cepat" } },
  { kunci = "ttsNada", judul = "Nada suara", nilai = { "0.7", "0.85", "1.0", "1.15", "1.3" },
    label = { "Rendah", "Agak rendah", "Normal", "Agak tinggi", "Tinggi" } },
  { kunci = "ttsVolume", judul = "Volume suara", nilai = { "0.3", "0.5", "0.7", "0.85", "1.0" },
    label = { "Pelan", "Agak pelan", "Sedang", "Agak keras", "Penuh" } },
  { kunci = "ttsJalur", judul = "Jalur volume suara", nilai = { "media", "dering", "notifikasi", "alarm", "aksesibilitas", "panggilan" },
    label = { "Media, musik dan video", "Nada dering", "Notifikasi", "Alarm", "Aksesibilitas, sama dengan pembaca layar", "Panggilan" } },
}
local PILIH = {}
for _, p in ipairs(PILIHAN) do PILIH[p.kunci] = p end

-- Susunan layar pengaturan
-- Disusun dalam 8 bagian (tiap "judul" = satu menu bertingkat).
local TAMPILAN = {
  { "judul", "Sumber Audio" },
  { "pilih", "skenario" },
  { "pilih", "mik" }, { "pilih", "mikSumber" }, { "pilih", "saluran" }, { "pilih", "batas" },
  { "pilih", "narasi" },
  { "pilih", "narasiGaya" },
  { "centang", "narasiMenu", "Narasikan juga menu Jieshuo sendiri, bukan hanya isi aplikasi" },
  { "tombol", "bCobaMik", "Coba mikrofon, rekam 5 detik lalu putar ulang" },

  { "judul", "Karakter Suara" },
  { "centang", "olah", "Aktifkan pengolah suara" },
  { "pilih", "gaya" }, { "pilih", "bass" }, { "pilih", "treble" }, { "pilih", "jelas" }, { "pilih", "imbang" },

  { "judul", "Pengendalian Kebisingan" },
  { "pilih", "bising" }, { "pilih", "dengung" }, { "pilih", "desis" }, { "pilih", "suaraOrang" },
  { "centang", "ns", "Penghilang bising bawaan HP" },
  { "centang", "aec", "Peredam gema bawaan HP" },
  { "pilih", "kunci" }, { "pilih", "kunciKuat" },
  { "pilih", "neuralRekam" },
  { "pilih", "air" },
  { "tombol", "bKalibrasi", "Kalibrasi pengunci suara dekat, 15 detik" },
  { "tombol", "bTempat", "Tempat kalibrasi tersimpan" },

  { "judul", "Jarak dan Arah" },
  { "pilih", "jarakMasuk" },
  { "centang", "duamik", "Mode dua mikrofon, hanya untuk HP di bawah setengah meter dari mulut. Suara pelan bisa ikut hilang" },

  { "judul", "Dinamika Suara" },
  { "pilih", "penguat" },
  { "centang", "agc", "Penguat suara otomatis bawaan HP" },
  { "centang", "agc2", "Perata volume otomatis AGC V2 saat merekam, menyeimbangkan suara pelan dan keras. Belum tentu didukung HP" },
  { "centang", "ratakan", "Penyamaan volume, supaya suara tidak pecah" },
  { "centang", "fade", "Fade masuk dan keluar" },

  { "judul", "Efek: Preset dan Suara" },
  { "pilih", "presetCantik" },
  { "pilih", "langkahSlider" },
  { "slider", "eqVok", "Equalizer vokal, kejernihan" },
  { "slider", "kompVok", "Kompresor vokal, ratakan seperti studio" },
  { "slider", "hangat", "Kehangatan suara" },
  { "slider", "chorus", "Chorus, menggandakan suara" },

  { "judul", "Efek: Gaung atau Ruang" },
  { "slider", "gJumlah", "Gaung, jumlah atau banyaknya gaung" },
  { "slider", "gJeda", "Gaung, jeda awal, jarak sebelum gaung muncul" },
  { "slider", "gPanjang", "Gaung, panjang ekor, lama gaung" },
  { "slider", "gUkuran", "Gaung, ukuran ruang" },
  { "slider", "gGelap", "Gaung, kehangatan, meredam nada tinggi" },
  { "slider", "gRendah", "Gaung, potong rendah, buang dengung bawah" },
  { "slider", "gRapat", "Gaung, kerapatan, kehalusan ekor" },
  { "slider", "gMod", "Gaung, modulasi, agar tidak terdengar logam" },
  { "slider", "gLebar", "Gaung, lebar stereo kiri-kanan, khusus rekaman stereo" },

  { "judul", "Efek: Gema atau Pantulan" },
  { "slider", "eJumlah", "Gema, jumlah atau banyaknya gema" },
  { "slider", "eJarak", "Gema, jarak antar pantulan" },
  { "slider", "ePantul", "Gema, banyak pantulan, berapa kali mengulang" },
  { "slider", "eCerah", "Gema, kecerahan pantulan" },
  { "slider", "ePingpong", "Gema, pingpong kiri kanan, khusus stereo" },
  { "slider", "lebar", "Pelebar stereo, khusus rekaman stereo" },

  { "judul", "Perekaman" },
  { "pilih", "format" }, { "pilih", "kualitas" },
  { "pilih", "dengar" }, { "pilih", "jedaDengar" },
  { "centang", "latensiRendah", "Dengar langsung latensi rendah, hanya earphone kabel. Suara Anda terdengar lebih cepat, tapi kalau HP tidak mendukung otomatis kembali ke cara biasa" },
  { "centang", "tawarKal", "Tawarkan kalibrasi dulu setiap sebelum merekam" },
  { "tombol", "bFormatHP", "Format yang didukung HP ini" },

  { "judul", "Hasil dan Berbagi" },
  { "pilih", "rapi" }, { "pilih", "rapiKualitas" }, { "pilih", "rapiJelas" },
  { "centang", "rapiRatakan", "Ratakan volume hasil bersih" },
  { "pilih", "neural" },
  { "centang", "rapiPindai", "Ingatkan rekaman yang belum dirapikan saat plugin dibuka" },
  { "tombol", "bRapikan", "Rapikan rekaman yang belum dirapikan sekarang" },
  { "centang", "bagikan", "Bagikan setelah selesai" },
  { "centang", "nama", "Beri nama saat selesai" },

  { "judul", "Profil dan Sistem" },
  { "centang", "suara", "Suara dan getar saat mulai dan berhenti" },
  { "pilih", "getarKuat" },
  { "centang", "bacakan", "Bacakan durasi dan ukuran file saat selesai" },
  { "centang", "pengingat", "Pengingat tiap 15 menit" },
  { "centang", "peringatan", "Peringatan suara terlalu pelan atau keras" },
  { "centang", "telepon", "Jeda otomatis saat ada telepon" },
  { "pilih", "ttsMesin" }, { "pilih", "ttsSuara" }, { "pilih", "ttsCepat" }, { "pilih", "ttsNada" },
  { "pilih", "ttsVolume" }, { "pilih", "ttsJalur" },
  { "tombol", "bTesSuara", "Tes suara pemberitahuan" },
  { "centang", "perbarui", "Periksa pembaruan otomatis, sekali sehari" },
  { "tombol", "bPeriksaHP", "Periksa kemampuan HP" },
  { "tombol", "bStatusFitur", "Laporan status fitur, apa yang dipakai dan belum" },
  { "tombol", "bLaporan", "Buat dan kirim laporan ke email" },
  { "tombol", "bPerbaruiPlugin", "Perbarui plugin sekarang" },
  { "tombol", "bPerbarui", "Perbarui pengolah suara sekarang" },
  { "tombol", "bPanduan", "Panduan penggunaan" },
}
-- Bagian yang tampil di mode Sederhana (sisanya hanya di Lanjutan)
local BAGIAN_SEDERHANA = { ["Sumber Audio"] = true, ["Karakter Suara"] = true, ["Perekaman"] = true, ["Hasil dan Berbagi"] = true }

local BITRATE = {
  m4a = { hemat = 64000, normal = 128000, tinggi = 192000 },
  opus = { hemat = 24000, normal = 48000, tinggi = 96000 },
}

local function labelDari(p, v, s)
  if p.dinamis then return tostring((s and s[p.kunci .. "Nama"]) or v) end
  for i, x in ipairs(p.nilai) do
    if x == v then return p.label[i] end
  end
  return v
end

local simpanSetelan
local function muatSetelan()
  local s = salin(AWAL)
  local isi = nil
  pcall(function() isi = bacaTeks(FILE_SETELAN) end)
  if not isi then return s, false end
  local t = bacaKunci(isi)
  for k, v in pairs(t) do
    if AWAL[k] ~= nil then s[k] = v end
  end
  -- Migrasi sekali: EQ mik jepit tak boleh menyala sendiri (hampir tak ada yang pakai mik jepit).
  if s.migJelas ~= "1" then
    s.rapiJelas = "mati"
    s.migJelas = "1"
    pcall(function() simpanSetelan(s) end)
  end
  return s, true
end

simpanSetelan = function(s)
  local t = {}
  for _, k in ipairs(URUTAN) do t[#t + 1] = k .. "=" .. tostring(s[k]) end
  tulisTeks(FILE_SETELAN, table.concat(t, "\n") .. "\n", false)
  REK.setelanSuara = nil
end

-- =====================================================
-- SUARA PEMBERITAHUAN (Google TTS atau mesin lain)
-- Mesin TTS disimpan di penyimpanan Android supaya tetap ada
-- walaupun ingatan plugin dihapus Jieshuo.
-- =====================================================
local USAGE_JALUR = { media = 1, dering = 6, notifikasi = 5, alarm = 4, aksesibilitas = 11, panggilan = 2 }

local function ambilTTS(mesin)
  local props = System.getProperties()
  local kunci = "bangjoni.perekam.tts." .. tostring(mesin)
  local t = props.get(kunci)
  if t == nil then
    local TTS = luajava.bindClass("android.speech.tts.TextToSpeech")
    local pendengar = TTS.OnInitListener{ onInit = function(status)
      pcall(function() System.getProperties().put(kunci .. ".status", tostring(status)) end)
    end }
    if mesin == "bawaan" then
      t = TTS(service, pendengar)
    else
      t = TTS(service, pendengar, mesin)
    end
    props.put(kunci, t)
  end
  local status = props.get(kunci .. ".status")
  return t, status ~= nil and tostring(status) == "0"
end

local function setelanSuara()
  if not REK.setelanSuara then REK.setelanSuara = muatSetelan() end
  return REK.setelanSuara
end

local function cariSuara(t, mesin, nama)
  REK.suaraObj = REK.suaraObj or {}
  local kunci = tostring(mesin) .. "|" .. tostring(nama)
  if REK.suaraObj[kunci] then return REK.suaraObj[kunci] end
  local hasil = nil
  pcall(function()
    local it = t.getVoices().iterator()
    while it.hasNext() do
      local v = it.next()
      if tostring(v.getName()) == nama then
        hasil = v
        break
      end
    end
  end)
  REK.suaraObj[kunci] = hasil
  return hasil
end

-- Mengucapkan teks dengan pengaturan s. Mengembalikan true kalau diucapkan oleh mesin TTS.
local function bicaraDengan(s, teks, antre)
  if s.ttsMesin == "jieshuo" then return false end
  local t, siap = ambilTTS(s.ttsMesin)
  if not siap then return false end
  t.setSpeechRate((tonumber(s.ttsCepat) or 1) + 0.0)
  t.setPitch((tonumber(s.ttsNada) or 1) + 0.0)
  local v = nil
  if s.ttsSuara ~= "otomatis" then v = cariSuara(t, s.ttsMesin, s.ttsSuara) end
  if v then
    t.setVoice(v)
  else
    pcall(function() t.setLanguage(Locale("id", "ID")) end)
  end
  pcall(function()
    local AB = luajava.bindClass("android.media.AudioAttributes$Builder")
    t.setAudioAttributes(AB().setUsage(USAGE_JALUR[s.ttsJalur] or 1).setContentType(1).build())
  end)
  local Bundle = luajava.bindClass("android.os.Bundle")
  local b = Bundle()
  b.putFloat("volume", (tonumber(s.ttsVolume) or 1) + 0.0)
  REK.nomorUcap = (REK.nomorUcap or 0) + 1
  local hasil = t.speak(teks, antre and 1 or 0, b, "perekam" .. REK.nomorUcap)
  if bulat(hasil) ~= 0 then return false end
  REK.ttsTerakhir = t
  return true
end

bicaraTTS = function(teks) return bicaraDengan(setelanSuara(), teks) end

-- Menunggu ucapan terakhir selesai, lalu menjalankan "lalu".
local function tungguSelesaiBicara(lalu, perkiraanMs)
  local t = REK.ttsTerakhir
  if not t then
    nanti(perkiraanMs, lalu)
    return
  end
  local mulai = System.currentTimeMillis()
  local sudah = false
  local function cek()
    local sedang = false
    pcall(function() sedang = t.isSpeaking() end)
    if sedang then sudah = true end
    local lama = System.currentTimeMillis() - mulai
    if (sudah and not sedang) or lama > 8000 or (not sudah and lama > 2000) then
      nanti(150, lalu)
    else
      nanti(100, cek)
    end
  end
  nanti(100, cek)
end

-- Menunggu mesin TTS siap (paling lama 2,5 detik), lalu mengucapkan dan menunggu selesai.
local function ucapkanLaluTunggu(teks, lalu)
  local s = setelanSuara()
  local mulai = System.currentTimeMillis()
  local function coba()
    local siap = true
    if s.ttsMesin ~= "jieshuo" then
      local ok, _, sp = pcall(ambilTTS, s.ttsMesin)
      siap = ok and sp
    end
    if siap or System.currentTimeMillis() - mulai > 2500 then
      bicara(teks)
      tungguSelesaiBicara(lalu, math.max(1500, #teks * 70))
    else
      nanti(200, coba)
    end
  end
  coba()
end

local function daftarMesin()
  local nilai, label = { "jieshuo" }, { "Suara Jieshuo" }
  local t = ambilTTS("bawaan")
  local daftar = t.getEngines()
  for i = 0, daftar.size() - 1 do
    local e = daftar.get(i)
    nilai[#nilai + 1] = tostring(e.name)
    label[#label + 1] = tostring(e.label)
  end
  return nilai, label
end

local function daftarSuara(mesin)
  local t, siap = ambilTTS(mesin)
  if not siap then return nil end
  local nilai, label = { "otomatis" }, { "Otomatis, bahasa Indonesia" }
  local n = 0
  local it = t.getVoices().iterator()
  while it.hasNext() do
    local v = it.next()
    local bahasa = tostring(v.getLocale().getLanguage())
    if bahasa == "in" or bahasa == "id" then
      n = n + 1
      local nama = tostring(v.getName())
      local internet = false
      pcall(function() internet = v.isNetworkConnectionRequired() end)
      nilai[#nilai + 1] = nama
      label[#label + 1] = "Suara " .. n .. ", " .. nama .. (internet and ", perlu internet" or "")
    end
  end
  return nilai, label
end

-- =====================================================
-- PUSTAKA PENGOLAH SUARA (pengolah.dex dari GitHub)
-- =====================================================
local function salinFile(dari, ke)
  local masuk = FileInputStream(dari)
  local keluar = FileOutputStream(ke)
  local buf = byte[8192]
  while true do
    local n = masuk.read(buf)
    if n <= 0 then break end
    keluar.write(buf, 0, n)
  end
  keluar.close()
  masuk.close()
end

local function unduhKe(url, tujuan, batasMs)
  local lama = nil
  pcall(function()
    local Builder = luajava.bindClass("android.os.StrictMode$ThreadPolicy$Builder")
    lama = StrictMode.getThreadPolicy()
    StrictMode.setThreadPolicy(Builder().permitAll().build())
  end)
  local ok, hasil = pcall(function()
    local conn = URL(url).openConnection()
    conn.setConnectTimeout(batasMs)
    conn.setReadTimeout(batasMs)
    conn.setInstanceFollowRedirects(true)
    local kode = conn.getResponseCode()
    if kode ~= 200 then
      conn.disconnect()
      error("kode HTTP " .. tostring(kode))
    end
    local masuk = conn.getInputStream()
    local keluar = FileOutputStream(tujuan)
    local buf = byte[8192]
    local total = 0
    while true do
      local n = masuk.read(buf)
      if n <= 0 then break end
      keluar.write(buf, 0, n)
      total = total + n
    end
    keluar.close()
    masuk.close()
    conn.disconnect()
    return total
  end)
  if lama then pcall(function() StrictMode.setThreadPolicy(lama) end) end
  if not ok then error(hasil) end
  return hasil
end

local function folderPustaka()
  local d = File(service.getFilesDir(), "pengolah")
  d.mkdirs()
  return d
end

-- Mengembalikan: siap (true/false), diperbarui (true/false), nomor versi
local function perbaruiPustaka(paksa)
  local dir = folderPustaka()
  local fDex = File(dir, "pengolah.dex")
  local fVer = File(dir, "versi.txt")
  local adaLokal = fDex.exists() and fDex.length() > 0
  local lokal = tonumber(((bacaTeks(fVer.getAbsolutePath()) or ""):match("%d+")) or "") or 0
  local sekarang = System.currentTimeMillis()
  local terakhir = tonumber(((bacaTeks(FILE_CEK) or ""):match("%d+")) or "") or 0

  if adaLokal and not paksa and sekarang - terakhir < 86400000 then
    return true, false, lokal
  end

  local tmpVer = File(dir, "versi.tmp")
  tmpVer.delete()
  local ok, err = pcall(unduhKe, URL_VERSI, tmpVer.getAbsolutePath(), 6000)
  if ok then
    pcall(tulisTeks, FILE_CEK, tostring(sekarang), false)
    local jauh = tonumber(((bacaTeks(tmpVer.getAbsolutePath()) or ""):match("%d+")) or "") or 0
    tmpVer.delete()
    if adaLokal and jauh <= lokal then return true, false, lokal end
    local tmpDex = File(dir, "unduhan.tmp")
    tmpDex.delete()
    local ok2, err2 = pcall(unduhKe, URL_DEX, tmpDex.getAbsolutePath(), 15000)
    if ok2 and tmpDex.length() > 0 then
      fDex.delete()
      if tmpDex.renameTo(fDex) then
        pcall(tulisTeks, fVer.getAbsolutePath(), tostring(jauh), false)
        REK.pustaka = nil
        catatLog("Pengolah suara diperbarui ke nomor " .. jauh)
        return true, true, jauh
      end
    else
      catatLog("Unduh pengolah suara gagal: " .. tostring(err2))
    end
  else
    catatLog("Cek versi pengolah suara gagal: " .. tostring(err))
  end

  if fDex.exists() and fDex.length() > 0 then return true, false, lokal end

  -- Cadangan: salinan manual di folder PerekamBangJoni
  local m = File(FILE_MANUAL_DEX)
  if m.exists() then
    fDex.delete()
    salinFile(m, fDex)
    REK.pustaka = nil
    catatLog("Memakai pengolah suara dari salinan manual")
    return true, false, 0
  end
  return false, false, 0
end

-- Membuat pengolah suara untuk satu rekaman. Mengembalikan objek, atau nil dan alasannya.
local function buatPengolah(s, ch, pakaiMonitor)
  local fAda = File(folderPustaka(), "pengolah.dex")
  local baru = false
  local nomorLokal = tonumber(((bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")) or "") or 0
  -- Versi 3.1 butuh pengolah nomor 3 ke atas (pengunci suara dekat dan dua mikrofon)
  if not (fAda.exists() and fAda.length() > 0) or nomorLokal < NOMOR_PENGOLAH_MIN then
    local siap
    siap, baru = perbaruiPustaka(true)
    if not siap then return nil, "Pengolah suara belum terunduh, periksa internet" end
  end
  -- Setiap nomor pengolah punya nama paket sendiri (bangjoni.suara.bNOMOR),
  -- supaya Jieshuo tidak tertukar dengan pengolah lama yang masih diingatnya.
  local nomorSekarang = tonumber(((bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")) or "") or 0
  -- Pengolah yang sudah dimuat disimpan di penyimpanan Android (System properties),
  -- supaya hanya dimuat sekali walaupun ingatan plugin dihapus Jieshuo.
  if not REK.pustaka or REK.pustakaNomor ~= nomorSekarang then
    local props = System.getProperties()
    local kunciProp = "bangjoni.perekam.pengolah." .. nomorSekarang
    local kelas = props.get(kunciProp)
    if kelas == nil then
      local fDex = File(folderPustaka(), "pengolah.dex")
      fDex.setReadOnly()
      local loader = DexClassLoader(fDex.getAbsolutePath(),
        service.getCodeCacheDir().getAbsolutePath(), nil, service.getClassLoader())
      local okK, k = pcall(function() return loader.loadClass("bangjoni.suara.b" .. nomorSekarang .. ".Pengolah") end)
      if not okK then k = loader.loadClass("bangjoni.suara.Pengolah") end
      kelas = k
      props.put(kunciProp, kelas)
      catatLog("Pengolah suara nomor " .. nomorSekarang .. " dimuat")
    end
    REK.pustaka = kelas
    REK.pustakaNomor = nomorSekarang
  end
  local p = REK.pustaka.newInstance()
  local function atur(k, v) p.atur(k, (tonumber(v) or 0) + 0.0) end
  atur("sr", SAMPLE_RATE)
  atur("ch", ch)
  atur("bising", TINGKAT[s.bising] or 0)
  atur("dengung", TINGKAT2[s.dengung] or 0)
  atur("jelas", ({ mati = 0, sedang = 1, kuat = 2 })[s.jelas] or 0)
  atur("bass", s.bass)
  atur("treble", s.treble)
  atur("desis", TINGKAT2[s.desis] or 0)
  atur("imbang", s.imbang)
  atur("ratakan", s.ratakan == "1" and 1 or 0)
  atur("penguat", s.penguat)
  atur("fade", s.fade == "1" and 1 or 0)
  atur("kunci", ({ mati = 0, jauh = 1, sedang = 2, dekat = 3, otomatis = 4, kalibrasi = 2 })[s.kunci] or 0)
  atur("kunciKuat", ({ halus = 1, sedang = 2, kuat = 3 })[s.kunciKuat] or 1)
  if s.kunci == "kalibrasi" then atur("kunciDb", s.kunciDb) end
  atur("jarak", ({ longgar = 0, sedang = 1, dekat = 2, sangatdekat = 3 })[s.jarakMasuk] or 0)
  atur("suaraorang", s.suaraOrang == "1" and 1 or 0)
  atur("neuralrekam", ({ mati = 0, ringan = 1, sedang = 2, penuh = 3 })[s.neuralRekam] or 0)
  atur("air", ({ mati = 0, ringan = 1, sedang = 2, penuh = 3 })[s.air] or 0)
  -- Efek suara cantik (nilai 0-100 persen langsung)
  atur("eqvok", s.eqVok); atur("kompvok", s.kompVok); atur("hangat", s.hangat)
  atur("chorus", s.chorus); atur("lebar", s.lebar)
  atur("gjumlah", s.gJumlah); atur("gjeda", s.gJeda); atur("gpanjang", s.gPanjang); atur("gukuran", s.gUkuran)
  atur("ggelap", s.gGelap); atur("grendah", s.gRendah); atur("grapat", s.gRapat); atur("gmod", s.gMod); atur("glebar", s.gLebar)
  atur("ejumlah", s.eJumlah); atur("ejarak", s.eJarak); atur("epantul", s.ePantul); atur("ecerah", s.eCerah); atur("epingpong", s.ePingpong)
  atur("monitor", pakaiMonitor and 1 or 0)
  atur("duamik", (s.duamik == "1" and ch == 2) and 1 or 0)
  p.siapkan()
  return p, baru and "Pengolah suara diperbarui" or nil
end

-- =====================================================
-- FORMAT FILE
-- =====================================================
local function int32(v)
  v = bulat(v)
  if v >= 2147483648 then v = v - 4294967296 end
  return v
end

local function headerWav(dataLen, sr, ch)
  local b = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
  b.put(String("RIFF").getBytes())
  b.putInt(int32(36 + dataLen))
  b.put(String("WAVEfmt ").getBytes())
  b.putInt(16)
  b.putShort(1)
  b.putShort(ch)
  b.putInt(sr)
  b.putInt(sr * ch * 2)
  b.putShort(ch * 2)
  b.putShort(16)
  b.put(String("data").getBytes())
  b.putInt(int32(dataLen))
  return b.array()
end

-- Header ADTS 7 byte, supaya file cadangan AAC tetap bisa diputar
-- walaupun HP mati mendadak
local function tulisAdts(R, panjang)
  local p = panjang + 7
  local freqIdx = 3 -- 48000 Hz
  local ch = R.ch
  local o = R.cadangan
  o.write(0xFF)
  o.write(0xF1)
  o.write((1 << 6) | (freqIdx << 2) | (ch >> 2))
  o.write(((ch & 3) << 6) | (p >> 11))
  o.write((p & 0x7FF) >> 3)
  o.write(((p & 7) << 5) | 0x1F)
  o.write(0xFC)
end

local function namaUnik(dasar, ext)
  local p = FOLDER_REKAMAN .. "/" .. dasar .. ext
  local n = 2
  while File(p).exists() do
    p = FOLDER_REKAMAN .. "/" .. dasar .. " (" .. n .. ")" .. ext
    n = n + 1
  end
  return p
end

local function ekstensi(path)
  return path:match("(%.[^%./]+)$") or ""
end

local function tanpaEkstensi(path)
  return (path:gsub("%.[^%./]+$", ""))
end

-- =====================================================
-- TEMPAT KALIBRASI DAN LOKASI
-- Disimpan di HP saja: nama|lintang|bujur|batas dB (atau "otomatis")
-- =====================================================
local function bacaTempat()
  local daftar = {}
  for baris in (bacaTeks(FILE_TEMPAT) or ""):gmatch("[^\n]+") do
    local f = {}
    for bagian in (baris .. "|"):gmatch("([^|]*)|") do f[#f + 1] = bagian end
    if f[4] then
      local kosong = function(v) return (v and v ~= "") and v or nil end
      daftar[#daftar + 1] = { nama = f[1], lat = tonumber(f[2]), lon = tonumber(f[3]), db = f[4],
        bising = kosong(f[5]), dengung = kosong(f[6]), jelas = kosong(f[7]) }
    end
  end
  return daftar
end

local function simpanTempat(daftar)
  local t = {}
  for _, x in ipairs(daftar) do
    t[#t + 1] = (x.nama:gsub("[|\n]", " ")) .. "|" .. (x.lat and string.format("%.6f", x.lat) or "") .. "|" ..
      (x.lon and string.format("%.6f", x.lon) or "") .. "|" .. tostring(x.db) .. "|" ..
      (x.bising or "") .. "|" .. (x.dengung or "") .. "|" .. (x.jelas or "")
  end
  tulisTeks(FILE_TEMPAT, table.concat(t, "\n") .. "\n", false)
end

local function izinLokasi()
  local ok, ada = pcall(function()
    return service.checkSelfPermission("android.permission.ACCESS_FINE_LOCATION") == 0
      or service.checkSelfPermission("android.permission.ACCESS_COARSE_LOCATION") == 0
  end)
  return ok and ada
end

-- Lokasi terakhir yang diketahui HP. Mengembalikan lintang, bujur, atau nil dan alasannya.
local function lokasiSekarang()
  if not izinLokasi() then return nil, nil, "izin" end
  local terbaik = nil
  pcall(function()
    local lm = service.getSystemService(Context.LOCATION_SERVICE)
    for _, sumber in ipairs({ "fused", "gps", "network", "passive" }) do
      local ok, l = pcall(function() return lm.getLastKnownLocation(sumber) end)
      if ok and l ~= nil and (terbaik == nil or l.getTime() > terbaik.getTime()) then terbaik = l end
    end
  end)
  if terbaik == nil then return nil, nil, "kosong" end
  if System.currentTimeMillis() - terbaik.getTime() > 3 * 3600 * 1000 then return nil, nil, "lama" end
  return terbaik.getLatitude(), terbaik.getLongitude()
end

local function jarakMeter(a1, o1, a2, o2)
  local r1, r2 = math.rad(a1), math.rad(a2)
  local da, dlo = math.rad(a2 - a1), math.rad(o2 - o1)
  local h = math.sin(da / 2) ^ 2 + math.cos(r1) * math.cos(r2) * math.sin(dlo / 2) ^ 2
  return 6371000 * 2 * math.atan(math.sqrt(h), math.sqrt(1 - h))
end

local function cariTempat(daftar, lat, lon)
  local pilihan, jarakMin = nil, nil
  for i, t in ipairs(daftar) do
    if t.lat and t.lon then
      local d = jarakMeter(lat, lon, t.lat, t.lon)
      if d <= JARAK_TEMPAT and (not jarakMin or d < jarakMin) then pilihan, jarakMin = i, d end
    end
  end
  return pilihan, jarakMin
end

-- Menentukan pengunci untuk rekaman ini berdasarkan tempat
local function tentukanPengunci(s, R)
  if s.kunci ~= "kalibrasi" then return s end
  local s2 = salin(s)
  local daftar = bacaTempat()
  local lat, lon = lokasiSekarang()
  if lat then
    local i = cariTempat(daftar, lat, lon)
    if i then
      local t = daftar[i]
      R.nomorTempat = i
      if t.db == "otomatis" then
        s2.kunci = "otomatis"
        R.infoKunci = "Memakai pengunci otomatis untuk " .. t.nama
      else
        s2.kunciDb = t.db
        R.infoKunci = "Memakai kalibrasi " .. t.nama
      end
      if t.bising or t.dengung or t.jelas or t.air or t.desis or t.penguat then
        s2.gaya = "sendiri"
        if t.bising then s2.bising = t.bising end
        if t.dengung then s2.dengung = t.dengung end
        if t.jelas then s2.jelas = t.jelas end
        if t.air then s2.air = t.air end
        if t.desis then s2.desis = t.desis end
        if t.penguat then s2.penguat = t.penguat end
      end
    else
      s2.kunci = "otomatis"
      R.infoKunci = "Tempat ini belum dikalibrasi, memakai pengunci otomatis"
    end
    return s2
  end
  if s.kunciTempat ~= "" then
    R.infoKunci = "Lokasi tidak diketahui, memakai kalibrasi " .. s.kunciTempat
  end
  return s2
end

-- =====================================================
-- MESIN PEREKAM
-- =====================================================
local function jenisEarphone(am)
  local hasil = nil
  pcall(function()
    for _, d in ipairs(luajava.astable(am.getDevices(AudioManager.GET_DEVICES_OUTPUTS))) do
      local t = bulat(d.getType())
      if t == 3 or t == 4 or t == 22 or t == 11 then hasil = "kabel" end
      if (t == 8 or t == 26 or t == 7 or t == 27) and not hasil then hasil = "Bluetooth" end
    end
  end)
  return hasil
end

-- Nama perangkat keluaran earphone yang sedang dipakai, untuk catatan rekaman
local function namaEarphone(am)
  local nama = nil
  pcall(function()
    for _, d in ipairs(luajava.astable(am.getDevices(AudioManager.GET_DEVICES_OUTPUTS))) do
      local t = bulat(d.getType())
      if t == 3 or t == 4 or t == 22 or t == 11 or t == 8 or t == 26 or t == 7 or t == 27 then
        local n = tostring(d.getProductName() or "")
        if n ~= "" then nama = n; return end
      end
    end
  end)
  return nama
end

local VOLUME_DENGAR = { pelan = 0.35, sedang = 0.65, keras = 1.0 }
-- Tingkat jeda dengar langsung: target penyangga keluaran (milidetik).
-- Semua mode biasa yang stabil; mode latensi rendah paksa dibuang karena bikin kresek.
local JEDA_DENGAR = {
  ["1"] = { ms = 40 },
  ["2"] = { ms = 55 },
  ["3"] = { ms = 70 },
  ["4"] = { ms = 100 },
  ["5"] = { ms = 140 },
  ["6"] = { ms = 200 },
}

local function aturDengar(R, now)
  if not R.dengarVol then return end
  local jenis = jenisEarphone(R.am)
  if jenis and not R.dengarAktif then
    local ok, err = pcall(function()
      if not R.trackDengar then
        local cfg = R.chIn == 2 and AudioFormat.CHANNEL_OUT_STEREO or AudioFormat.CHANNEL_OUT_MONO
        local minB = AudioTrack.getMinBufferSize(R.sr, cfg, AudioFormat.ENCODING_PCM_16BIT)
        local tk = JEDA_DENGAR[R.s.jedaDengar] or JEDA_DENGAR["5"]
        local target = R.sr * R.chIn * 2 * tk.ms // 1000
        local besar = math.max(minB, target)
        local dibuat = false
        -- Jalur latensi rendah: hanya opsional dan hanya untuk earphone kabel/USB.
        -- Kalau gagal dibuat, otomatis kembali ke cara lama yang terbukti berbunyi.
        if R.s.latensiRendah == "1" and jenis ~= "Bluetooth" then
          local okCepat = pcall(function()
            local besarCepat = math.max(minB, R.sr * R.chIn * 2 * 20 // 1000) -- sekitar 20 milidetik
            local attr = AudioAttributes.Builder()
              .setUsage(AudioAttributes.USAGE_MEDIA)
              .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
              .build()
            local fmt = AudioFormat.Builder()
              .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
              .setSampleRate(R.sr)
              .setChannelMask(cfg)
              .build()
            local b = AudioTrack.Builder()
              .setAudioAttributes(attr)
              .setAudioFormat(fmt)
              .setBufferSizeInBytes(besarCepat)
              .setTransferMode(AudioTrack.MODE_STREAM)
            pcall(function() b.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY) end)
            local tr = b.build()
            if tr.getState() ~= AudioTrack.STATE_INITIALIZED then tr.release(); error("track latensi rendah gagal init") end
            R.trackDengar = tr
            R.trackDengarBesar = besarCepat
            R.dengarCepat = true
          end)
          if okCepat then
            dibuat = true
          else
            R.trackDengar = nil
            catatLog("Dengar langsung latensi rendah tidak didukung, kembali ke cara biasa")
          end
        end
        if not dibuat then
          -- Cara lama (STREAM_MUSIC) yang terbukti berbunyi; latensi diatur lewat ukuran penyangga.
          R.trackDengar = AudioTrack(AudioManager.STREAM_MUSIC, R.sr, cfg, AudioFormat.ENCODING_PCM_16BIT, besar, AudioTrack.MODE_STREAM)
          R.trackDengarBesar = besar
          R.dengarCepat = false
        end
        R.trackDengar.setVolume(R.dengarVol)
      end
      R.trackDengar.flush()
      R.trackDengar.play()
    end)
    if ok then
      R.dengarAktif = true
      R.dengarPeringatan = false
      if R.olah then pcall(function() R.olah.kosongkanMonitor() end) end
      local jeda = bulat(R.trackDengarBesar * 1000 / (R.sr * R.chIn * 2)) + 55 + (jenis == "Bluetooth" and 200 or 0)
      local nm = namaEarphone(R.am)
      catatLog("Dengar langsung aktif lewat earphone " .. jenis .. (nm and (" (" .. nm .. ")") or "") .. (R.dengarCepat and ", mode latensi rendah" or "") .. ", tingkat " .. tostring(R.s.jedaDengar) .. ", perkiraan jeda " .. jeda .. " milidetik")
      if R.s.suara == "1" then
        bicara("Dengar langsung, jeda sekitar " .. jeda .. " milidetik" .. (jenis == "Bluetooth" and ", lewat Bluetooth" or "") .. ".")
      end
    else
      R.dengarVol = nil
      catatLog("Dengar langsung gagal: " .. tostring(err))
    end
  elseif not jenis and R.dengarAktif then
    R.dengarAktif = false
    pcall(function() R.trackDengar.pause() end)
    pcall(function() R.trackDengar.flush() end)
    catatLog("Earphone terputus, dengar langsung berhenti. Rekaman tetap berjalan.")
  elseif not jenis and not R.dengarAktif and not R.dengarPeringatan then
    -- Dengar langsung dinyalakan tapi tidak ada earphone keluaran: beri tahu, jangan biarkan sunyi
    R.dengarPeringatan = true
    catatLog("Dengar langsung menyala tapi earphone tidak terdeteksi")
    if R.s.suara == "1" then
      bicara("Earphone tidak terdeteksi, mungkin baterai habis atau belum tersambung. Dengar langsung mati, rekaman tetap jalan.")
    end
  end
end

local function kirimDengar(R, data, n)
  if not R.dengarAktif or n <= 0 then return end
  pcall(function() R.trackDengar.write(data, 0, n, AudioTrack.WRITE_NON_BLOCKING) end)
end
local function tulisData(R, n)
  if R.raf then
    R.raf.write(R.buf, 0, n)
    R.ditulis = R.ditulis + n
    return true
  end
  local idx = R.codec.dequeueInputBuffer(0)
  if idx < 0 then return false end
  local ib = R.codec.getInputBuffer(idx)
  ib.clear()
  local len = math.min(n, ib.remaining())
  ib.put(R.buf, 0, len)
  local pts = (R.ditulis * 1000000) // R.bpd
  R.codec.queueInputBuffer(idx, 0, len, pts, 0)
  R.ditulis = R.ditulis + len
  return true
end

local function kuras(R, akhir)
  local info = R.info
  local batas = akhir and 300 or 50
  for _ = 1, batas do
    local idx = R.codec.dequeueOutputBuffer(info, akhir and 10000 or 0)
    if idx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED then
      R.track = R.muxer.addTrack(R.codec.getOutputFormat())
      R.muxer.start()
      R.muxMulai = true
    elseif idx >= 0 then
      local ob = R.codec.getOutputBuffer(idx)
      local flags = bulat(info.flags)
      local size = bulat(info.size)
      if size > 0 and (flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 and R.muxMulai then
        R.muxer.writeSampleData(R.track, ob, info)
        if R.cadangan then
          local data = byte[size]
          ob.position(info.offset)
          ob.get(data)
          tulisAdts(R, size)
          R.cadangan.write(data)
        end
      end
      R.codec.releaseOutputBuffer(idx, false)
      if (flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) ~= 0 then return true end
    elseif idx == MediaCodec.INFO_TRY_AGAIN_LATER then
      if not akhir then return false end
    end
  end
  return false
end

local function nilaiDetik(R)
  local now = System.currentTimeMillis()
  local terjeda = R.jeda or R.jedaTelepon
  -- Deteksi mikrofon bisu (akses mikrofon dimatikan atau dipakai aplikasi lain)
  if R.puncak == 0 then R.detikNol = R.detikNol + 1 else R.detikNol = 0 end
  if R.tes and R.puncak > (R.tesMax or 0) then R.tesMax = R.puncak end
  if R.detikNol >= 3 and now - R.bisuTerakhir > 30000 then
    R.bisuTerakhir = now
    if R.mikLuar or R.mikMinta == "eksternal" or R.mikMinta == "bluetooth" then
      catatLog("Peringatan: mik eksternal/Bluetooth tidak menangkap suara (3 detik sunyi)")
      bicara("Mik eksternal tidak ada suara. Periksa baterai, sambungan, atau colokannya.")
    else
      catatLog("Peringatan: mikrofon tidak menangkap suara (3 detik sunyi total)")
      bicara("Peringatan, mikrofon tidak menangkap suara. Periksa akses mikrofon, atau tutup aplikasi lain yang memakai mikrofon.")
    end
  end
  if R.s.peringatan == "1" and not R.tes and not terjeda then
    if R.puncak > 0 and R.puncak < 700 then
      R.detikPelan = R.detikPelan + 1
    else
      R.detikPelan = 0
    end
    if R.detikPelan >= 30 and now - R.peringatTerakhir > 120000 then
      R.peringatTerakhir = now
      R.detikPelan = 0
      catatLog("Peringatan: suara terlalu pelan selama 30 detik, puncak " .. R.puncak)
      bicara("Suara terlalu pelan. Dekatkan HP ke sumber suara.")
    end
    if R.klip >= 3 and now - R.peringatTerakhir > 60000 then
      R.peringatTerakhir = now
      catatLog("Peringatan: suara terlalu keras, pecah " .. R.klip .. " kali dalam 1 detik")
      bicara("Suara terlalu keras. Jauhkan HP sedikit.")
    end
  end

  -- Ringkasan tiap menit untuk laporan
  local db = -120
  if R.jumSampel > 0 then
    db = 10 * math.log(R.jumKuadrat / R.jumSampel / 1073741824 + 1e-12, 10)
  end
  local m = R.mnt
  m.detik = m.detik + 1
  m.jumDb = m.jumDb + db
  if R.puncak > m.puncak then m.puncak = R.puncak end
  m.klip = m.klip + R.klip
  if R.puncak < 300 then m.hening = m.hening + 1 end
  if terjeda then m.jeda = m.jeda + 1 end
  if m.detik >= 60 and not R.tes then
    R.menitKe = R.menitKe + 1
    local puncakDb = 20 * math.log(m.puncak / 32768 + 1e-9, 10)
    local wall = (now - R.mulaiMs) / 1000
    local tersendat = wall - R.dibaca / R.bpdIn
    local t = string.format("Menit %d: suara rata-rata %.0f dB, puncak %.0f dB, pecah %d kali, hening %d%%, dijeda %d detik, tersendat %.1f detik",
      R.menitKe, m.jumDb / m.detik, puncakDb, m.klip, bulat(m.hening * 100 / m.detik), m.jeda, math.max(0, tersendat))
    if R.olah then
      local ok, beban = pcall(function() return R.olah.stat("beban_ms") / math.max(1, R.olah.stat("detik")) end)
      if ok then t = t .. string.format(", beban pengolah %.1f ms per detik", beban) end
      pcall(function()
        local ft, fc = R.olah.stat("frame_total"), R.olah.stat("frame_tutup")
        local dt = ft - (R.mntFt or 0)
        if dt > 0 and fc > 0 then
          t = t .. string.format(", pengunci menutup %.0f%%", (fc - (R.mntFc or 0)) * 100 / dt)
        end
        R.mntFt, R.mntFc = ft, fc
      end)
    end
    catatLog(t)
    R.mnt = { detik = 0, jumDb = 0, puncak = 0, klip = 0, hening = 0, jeda = 0 }
  end
  R.jumKuadrat = 0
  R.jumSampel = 0
end

local function analisa(R, n)
  local bb = R.bb
  local puncak = R.puncak
  local klip = R.klip
  local jk, js = 0, 0
  for i = 0, n - 2, 96 do
    local v = bb.getShort(i)
    jk = jk + v * v
    js = js + 1
    if v < 0 then v = -v end
    if v > puncak then puncak = v end
    if v >= 32000 then klip = klip + 1 end
  end
  R.jumKuadrat = R.jumKuadrat + jk
  R.jumSampel = R.jumSampel + js
  R.puncak = puncak
  R.klip = klip
  R.jendela = R.jendela + n
  if R.jendela >= R.bpdIn then
    nilaiDetik(R)
    R.jendela = 0
    R.puncak = 0
    R.klip = 0
  end
end

local function periksaBerkala(R)
  local now = System.currentTimeMillis()
  if now < R.cekMs then return end
  R.cekMs = now + 1000
  -- Tanda hidup di penyimpanan Android: kalau Jieshuo membuat ingatan plugin baru,
  -- ingatan baru tahu rekaman ini masih berjalan dan bisa mengirim perintah ke sini.
  pcall(function() System.getProperties().put("bangjoni.perekam.detak", tostring(now)) end)
  local detik = R.ditulis / R.bpd

  -- Jeda otomatis saat telepon
  if R.s.telepon == "1" and not R.tes and R.am then
    local mode = R.am.getMode()
    local sibuk = (mode == AudioManager.MODE_IN_CALL or mode == AudioManager.MODE_RINGTONE
      or mode == AudioManager.MODE_IN_COMMUNICATION)
    if sibuk and not R.jedaTelepon then
      R.jedaTelepon = true
      catatLog("Dijeda otomatis karena telepon")
      bicara("Ada telepon. Rekaman dijeda.")
    elseif not sibuk and R.jedaTelepon then
      R.jedaTelepon = false
      catatLog("Telepon selesai, rekaman dilanjutkan otomatis")
      bicara("Telepon selesai. Rekaman dilanjutkan.")
    end
  end

  -- Catat layar mati dan nyala
  if not R.tes then
    pcall(function()
      local nyala = R.pm.isInteractive()
      if R.layar ~= nil and nyala ~= R.layar then
        catatLog(nyala and "Layar dinyalakan" or "Layar dimatikan, rekaman tetap berjalan")
      end
      R.layar = nyala
    end)
  end

  -- Aba-aba getar di detik 5 kalibrasi: tanda mulai bicara (jatuh di sela antar-jendela, tak mengotori ukuran)
  if R.kal and not R.kalGetar and R.ditulis / R.bpdIn >= 5 then R.kalGetar = true; pcall(getar) end
  -- Tes bandingkan 7 detik, kalibrasi 15 detik
  if R.tes and R.ditulis / R.bpdIn >= (R.kal and 15 or 7) then berhentiSimpan() return end

  -- Dengar langsung, mikrofon dibungkam, dan suhu HP (tiap 3 detik)
  if not R.tes and now >= (R.cek3Ms or 0) then
    R.cek3Ms = now + 3000
    aturDengar(R, now)
    pcall(function()
      local daftar = R.am.getActiveRecordingConfigurations()
      for i = 0, daftar.size() - 1 do
        local c = daftar.get(i)
        if c.getClientAudioSessionId() == R.sid then
          local diam = c.isClientSilenced()
          if diam and not R.dibungkam then
            R.dibungkam = true
            catatLog("PERINGATAN: mikrofon dibungkam oleh aplikasi lain")
            bicara("Peringatan, mikrofon dibungkam oleh aplikasi lain.")
          elseif not diam and R.dibungkam then
            R.dibungkam = false
            catatLog("Mikrofon kembali normal, tidak dibungkam lagi")
          end
        end
      end
    end)
    pcall(function()
      local suhu = bulat(R.pm.getCurrentThermalStatus())
      if R.suhu ~= nil and suhu ~= R.suhu then
        local nama = { [0] = "normal", "hangat ringan", "hangat", "panas", "sangat panas", "darurat", "mati" }
        catatLog("Suhu HP berubah: " .. tostring(nama[suhu] or suhu))
      end
      R.suhu = suhu
    end)
  end

  -- Berhenti otomatis
  local batas = tonumber(R.s.batas) or 0
  if not R.tes and batas > 0 and detik >= batas * 60 then
    bicara("Batas waktu tercapai.")
    berhentiSimpan("batas waktu")
    return
  end

  -- Memori hampir penuh
  if now >= R.memMs then
    R.memMs = now + 30000
    if File(AKAR).getUsableSpace() < 150 * MB then
      bicara("Memori hampir penuh. Rekaman dihentikan dan disimpan.")
      berhentiSimpan("memori hampir penuh")
      return
    end
  end

  -- Batas ukuran WAV
  if R.raf and R.ditulis > 3900000000 then
    bicara("Batas ukuran file WAV tercapai. Rekaman dihentikan dan disimpan.")
    berhentiSimpan("batas ukuran WAV")
    return
  end

  -- Pengingat berkala
  if R.s.pengingat == "1" and not R.tes and not R.jeda and detik >= R.pengingatBerikut then
    R.pengingatBerikut = R.pengingatBerikut + 900
    bicara("Masih merekam, " .. formatDurasi(detik))
  end

  -- Pengingat kalau lupa melanjutkan jeda
  if R.jeda and not R.melanjutkan and now >= R.jedaIngat then
    R.jedaIngat = now + 300000
    bicara("Rekaman masih dijeda. Jalankan plugin untuk melanjutkan.")
  end

  -- Simpan cadangan secara berkala
  if R.cadangan and now >= R.flushMs then
    R.flushMs = now + 5000
    R.cadangan.flush()
  end
end

local function detak(R)
  local buang = R.buangSampaiMs and System.currentTimeMillis() < R.buangSampaiMs
  for _ = 1, 16 do
    if not R.tunda then
      local n = R.rec.read(R.buf, 0, CHUNK, AudioRecord.READ_NON_BLOCKING)
      n = bulat(n)
      if n < 0 then error("Gagal membaca mikrofon, kode " .. n) end
      if n == 0 then break end
      R.dibaca = R.dibaca + n
      analisa(R, n)
      if R.tes and buang then
        -- abaikan bunyi tanda di awal tes
      elseif R.tes then
        -- Tes Bandingkan: simpan sebelum dan sesudah diolah
        R.raf.write(R.buf, 0, n)
        R.ditulis = R.ditulis + n
        if R.olah then
          System.arraycopy(R.buf, 0, R.buf2, 0, n)
          R.olah.proses(R.buf2, n)
          local m = n
          if R.mono then m = bulat(R.olah.jadikanMono(R.buf2, n)) end
          R.rafOlah.write(R.buf2, 0, m)
          R.ditulisOlah = R.ditulisOlah + m
        end
      elseif not (R.jeda or R.jedaTelepon or buang) then
        if R.olah then
          local okOlah, errOlah = pcall(function() R.olah.proses(R.buf, n) end)
          if okOlah then
            if R.dengarAktif then
              local m = bulat(R.olah.ambilMonitor(R.bufMon, 16384))
              kirimDengar(R, R.bufMon, m)
            end
          else
            R.olah = nil
            catatLog("Pengolah suara bermasalah: " .. tostring(errOlah))
            bicara("Pengolah suara bermasalah. Rekaman dilanjutkan tanpa pengolah.")
          end
        else
          kirimDengar(R, R.buf, n)
        end
        if R.mono then n = bulat(R.olahMono.jadikanMono(R.buf, n)) end
        R.tunda = n
      end
    end
    if R.tunda then
      if tulisData(R, R.tunda) then
        R.tunda = nil
      else
        break
      end
    end
  end
  if R.codec then kuras(R, false) end
  periksaBerkala(R)
end

local function jalankanDetak(R)
  R.runnable = Runnable{ run = function()
    if REK.R ~= R or not R.hidup then return end
    pcall(function()
      local props = System.getProperties()
      local perintah = props.get("bangjoni.perekam.perintah")
      if perintah ~= nil and tostring(perintah) == "menu" then
        props.put("bangjoni.perekam.perintah", "")
        REK.bukaMenu()
      end
    end)
    local ok, err = pcall(detak, R)
    if not ok then
      gagal("Rekaman berhenti karena kesalahan", err)
      pcall(berhentiSimpan, "kesalahan")
      return
    end
    if R.hidup then REK.handler.postDelayed(R.runnable, R.interval or 40) end
  end }
  REK.handler.postDelayed(R.runnable, R.interval or 40)
end

local function hentikanMesin(R)
  R.hidup = false
  R.berhentiMs = System.currentTimeMillis()
  pcall(function() System.getProperties().put("bangjoni.perekam.detak", "0") end)
  if R.trackDengar then
    pcall(function() R.trackDengar.stop() end)
    pcall(function() R.trackDengar.release() end)
    R.trackDengar = nil
    R.dengarAktif = false
  end
  pcall(function() R.rec.stop() end)
  pcall(function() R.rec.release() end)
  if R.btSco then
    pcall(function()
      local am = service.getSystemService(Context.AUDIO_SERVICE)
      am.setBluetoothScoOn(false); am.stopBluetoothSco()
    end)
    R.btSco = nil
  end
  for _, e in ipairs(R.efek or {}) do
    pcall(function() e.release() end)
  end
  -- Tulis data yang tertunda, lalu ekor pengolah suara (fade keluar)
  if not R.batal and not R.tes then
    pcall(function()
      local function tulisPenuh(n)
        R.tunda = n
        for _ = 1, 50 do
          if tulisData(R, R.tunda) then R.tunda = nil return end
          if R.codec then kuras(R, false) end
        end
        R.tunda = nil
      end
      if R.tunda then tulisPenuh(R.tunda) end
      if R.olah then
        R.olah.mulaiSelesai()
        for _ = 1, 2000 do
          local m = bulat(R.olah.ambilSisa(R.buf, CHUNK))
          if m <= 0 then break end
          if R.mono then m = bulat(R.olahMono.jadikanMono(R.buf, m)) end
          tulisPenuh(m)
        end
      end
    end)
  end
  if R.tes and R.rafOlah then
    pcall(function()
      if R.olah then
        R.olah.mulaiSelesai()
        for _ = 1, 2000 do
          local m = bulat(R.olah.ambilSisa(R.buf2, CHUNK))
          if m <= 0 then break end
          if R.mono then m = bulat(R.olah.jadikanMono(R.buf2, m)) end
          R.rafOlah.write(R.buf2, 0, m)
          R.ditulisOlah = R.ditulisOlah + m
        end
      end
      R.rafOlah.seek(0)
      R.rafOlah.write(headerWav(R.ditulisOlah, R.sr, R.ch))
      R.rafOlah.close()
    end)
  end
  if R.codec then
    if not R.batal then
      pcall(function()
        local idx = -1
        for _ = 1, 50 do
          idx = R.codec.dequeueInputBuffer(10000)
          if idx >= 0 then break end
          kuras(R, false)
        end
        if idx >= 0 then
          R.codec.queueInputBuffer(idx, 0, 0, (R.ditulis * 1000000) // R.bpd,
            MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        end
        kuras(R, true)
      end)
    end
    pcall(function() R.codec.stop() end)
    pcall(function() R.codec.release() end)
  end
  if R.muxer then
    local ok = pcall(function()
      if R.muxMulai then R.muxer.stop() end
    end)
    R.muxOk = ok and R.muxMulai == true
    pcall(function() R.muxer.release() end)
  end
  if R.cadangan then pcall(function() R.cadangan.close() end) end
  if R.raf then
    pcall(function()
      R.raf.seek(0)
      R.raf.write(headerWav(R.ditulis, R.sr, R.chRaf or R.ch))
      R.raf.close()
    end)
  end
  pcall(function()
    if R.wl and R.wl.isHeld() then R.wl.release() end
  end)
  REK.aktif = false
end

local function siapkanEncoder(R, format)
  local mime = (format == "opus") and "audio/opus" or "audio/mp4a-latm"
  local br = BITRATE[format][R.s.kualitas] or BITRATE[format].tinggi
  if R.ch == 2 then br = math.min(br * 2, 320000) end
  local fmt = MediaFormat.createAudioFormat(mime, R.sr, R.ch)
  fmt.setInteger(MediaFormat.KEY_BIT_RATE, br)
  fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
  if format == "m4a" then
    fmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
  end
  R.codec = MediaCodec.createEncoderByType(mime)
  R.codec.configure(fmt, nil, nil, MediaCodec.CONFIGURE_FLAG_ENCODE)
  R.codec.start()
  local keluaran
  if format == "opus" then
    keluaran = MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG
  else
    keluaran = MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
  end
  R.muxer = MediaMuxer(R.path, keluaran)
  R.track = -1
  R.info = MediaCodec.BufferInfo()
  if format == "m4a" then
    R.cadangan = BufferedOutputStream(FileOutputStream(FILE_CADANGAN), 65536)
  end
end

local function bersihkanGagal(R)
  R.batal = true
  pcall(hentikanMesin, R)
  hapus(R.path)
  hapus(FILE_CADANGAN)
  hapus(FILE_STATUS)
  REK.aktif = false
  REK.R = nil
end

local function siapkan(R, s, modeTes)
  File(FOLDER_REKAMAN).mkdirs()
  File(FOLDER_DATA).mkdirs()
  if File(AKAR).getUsableSpace() < 300 * MB then
    error("Memori hampir penuh. Kosongkan memori dulu")
  end

  -- Pengolah suara (disiapkan sebelum mikrofon dibuka)
  if s.olah == "1" then
    local sp
    if R.kal then
      sp = salin(s)
      sp.kunci = "mati" -- kalibrasi mengukur suara olahan tanpa pengunci
    else
      sp = tentukanPengunci(s, R)
      if sp.duamik == "1" and sp.kunci ~= "mati" and R.chIn == 2 then
        R.infoKunci = (R.infoKunci and (R.infoKunci .. ". ") or "") .. "Pengunci dilonggarkan karena mode dua mikrofon"
      end
    end
    local ok, p, info = pcall(buatPengolah, sp, R.chIn, R.dengarVol ~= nil)
    if ok and p then
      R.olah = p
      R.infoOlah = info
    else
      R.infoOlah = "Merekam tanpa pengolah suara, rinciannya ada di log"
      catatLog("Pengolah suara tidak dipakai: " .. tostring(ok and info or p))
    end
  end

  -- Versi pengolah 3.2 ke atas: mode dua mikrofon disimpan mono, dan dengar langsung
  if R.olah then
    local okV, vv = pcall(function() return tostring(R.olah.versi()) end)
    -- Baca versi per bagian: "3.10" harus terbaca lebih baru dari 3.2, bukan jadi 3.1.
    local vMayor, vMinor = tostring(vv):match("(%d+)%.(%d+)")
    local baru = okV and vMayor ~= nil and (tonumber(vMayor) > 3 or (tonumber(vMayor) == 3 and tonumber(vMinor) >= 2))
    if not baru then R.dengarVol = nil end
    if baru and s.duamik == "1" and R.chIn == 2 then
      R.mono = true
      R.olahMono = R.olah
      R.ch = 1
      R.bpd = R.sr * 2
    end
  end
  R.chRaf = modeTes and R.chIn or R.ch

  -- Mikrofon
  local sumber = MediaRecorder.AudioSource.MIC
  if s.mik == "atas" then sumber = MediaRecorder.AudioSource.CAMCORDER end
  if s.mik == "mentah" then
    local okM, dukung = pcall(function()
      return tostring(service.getSystemService(Context.AUDIO_SERVICE).getProperty("android.media.property.SUPPORT_AUDIO_SOURCE_UNPROCESSED"))
    end)
    if okM and dukung == "true" then
      sumber = MediaRecorder.AudioSource.UNPROCESSED
      R.mikMentah = true
    else
      R.infoMentah = "Mikrofon mentah tidak didukung HP ini, memakai mikrofon biasa"
    end
  end
  if s.mikSumber == "bluetooth" then
    -- Mik Bluetooth butuh mode telepon (SCO); kualitasnya sempit
    sumber = MediaRecorder.AudioSource.VOICE_COMMUNICATION
    pcall(function()
      local am = service.getSystemService(Context.AUDIO_SERVICE)
      am.startBluetoothSco(); am.setBluetoothScoOn(true)
    end)
    R.btSco = true
  end
  local chCfg = (R.chIn == 2) and AudioFormat.CHANNEL_IN_STEREO or AudioFormat.CHANNEL_IN_MONO
  local minBuf = AudioRecord.getMinBufferSize(R.sr, chCfg, AudioFormat.ENCODING_PCM_16BIT)
  if minBuf <= 0 then error("Pengaturan mikrofon ini tidak didukung HP") end
  local besar = math.max(minBuf * 4, R.bpdIn * 2)
  R.rec = AudioRecord(sumber, R.sr, chCfg, AudioFormat.ENCODING_PCM_16BIT, besar)
  if R.rec.getState() ~= AudioRecord.STATE_INITIALIZED then
    error("Mikrofon tidak bisa dibuka. Mungkin sedang dipakai aplikasi lain, atau izin mikrofon belum diberikan")
  end

  -- Pilih perangkat mikrofon menurut Sumber mikrofon
  R.mikMinta = s.mikSumber or "otomatis"
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    local daftar = luajava.astable(am.getDevices(AudioManager.GET_DEVICES_INPUTS))
    local luar, dalam, bt
    for _, d in ipairs(daftar) do
      local t = bulat(d.getType())
      if t == AudioDeviceInfo.TYPE_WIRED_HEADSET or t == AudioDeviceInfo.TYPE_USB_DEVICE
        or t == AudioDeviceInfo.TYPE_USB_HEADSET or t == 12 then
        luar = luar or d
      elseif t == AudioDeviceInfo.TYPE_BUILTIN_MIC then
        dalam = dalam or d
      elseif t == 7 then
        bt = bt or d
      end
    end
    local pilih
    if R.mikMinta == "hp" then
      pilih = dalam
    elseif R.mikMinta == "eksternal" then
      if luar then pilih = luar else R.mikKosong = "eksternal"; pilih = dalam end
    elseif R.mikMinta == "bluetooth" then
      if bt then pilih = bt else pilih = nil end  -- biar SCO yang mengarahkan; pengumuman nanti yang benar
    else -- otomatis
      pilih = luar or dalam
    end
    if pilih then
      R.rec.setPreferredDevice(pilih)
      R.mikLuar = (luar ~= nil and pilih == luar)
    end
  end)

  -- Efek suara bawaan HP
  local sid = R.rec.getAudioSessionId()
  R.sid = sid
  R.efek = {}
  local tidakAda = {}
  local function pasang(kelas, aktif, nama)
    if not aktif then return end
    local ok = pcall(function()
      if kelas.isAvailable() then
        local x = kelas.create(sid)
        if x then
          x.setEnabled(true)
          table.insert(R.efek, x)
          return
        end
      end
      error("tidak ada")
    end)
    if not ok then table.insert(tidakAda, nama) end
  end
  pasang(NoiseSuppressor, s.ns == "1", "penghilang bising")
  pasang(AutomaticGainControl, s.agc == "1", "penguat suara")
  pasang(AcousticEchoCanceler, s.aec == "1", "peredam gema")
  -- AGC V2: efek vendor (Samsung) lewat UUID, dipasang ke sesi rekam yang sama
  if s.agc2 == "1" then
    local okA, pesanA = pcall(function()
      local AE = luajava.bindClass("android.media.audiofx.AudioEffect")
      local tipe, uuid
      for _, d in ipairs(luajava.astable(AE.queryEffects())) do
        if tostring(d.name or ""):lower():find("gain control v2") then
          tipe = d.type; uuid = d.uuid; break
        end
      end
      if not uuid then error("tidak ada di HP") end
      local efek = luajava.newInstance("android.media.audiofx.AudioEffect", tipe, uuid, 0, sid)
      efek.setEnabled(true)
      table.insert(R.efek, efek)
    end)
    if okA then
      catatLog("AGC V2 (perata volume otomatis) dipasang")
    else
      catatLog("AGC V2 tidak bisa dipasang: " .. tostring(pesanA))
      table.insert(tidakAda, "perata volume AGC V2")
    end
  end
  if #tidakAda > 0 then
    R.infoEfek = (table.concat(tidakAda, " dan ") .. " tidak tersedia di HP ini"):gsub("^%l", string.upper)
    catatLog(R.infoEfek)
  end

  -- File keluaran
  local dasar = "Rekaman " .. waktuSekarang("dd-MM-yyyy 'jam' HH.mm")
  -- MP3: rekam dulu sebagai WAV, lalu diubah ke MP3 saat selesai (Android tak punya encoder MP3)
  if R.format == "mp3" and not modeTes then
    R.mp3 = true
    R.mp3kbps = ({ hemat = 96, normal = 128, tinggi = 192 })[R.s.kualitas] or 128
    R.format = "wav"
  end
  if R.format == "wav" then
    R.path = modeTes and FILE_TES or namaUnik(dasar, ".wav")
    hapus(R.path)
    R.raf = RandomAccessFile(R.path, "rw")
    R.raf.setLength(0)
    R.raf.write(headerWav(0, R.sr, R.chRaf))
    if modeTes and R.olah then
      hapus(FILE_TES_OLAH)
      R.rafOlah = RandomAccessFile(FILE_TES_OLAH, "rw")
      R.rafOlah.setLength(0)
      R.rafOlah.write(headerWav(0, R.sr, R.ch))
    end
  else
    if R.format == "opus" then
      R.path = namaUnik(dasar, ".ogg") -- wadah OGG, bisa diputar di WhatsApp
      local ok, err = pcall(siapkanEncoder, R, "opus")
      if not ok then
        catatLog("Opus gagal: " .. tostring(err))
        pcall(function() R.codec.release() end)
        pcall(function() R.muxer.release() end)
        hapus(R.path)
        R.codec, R.muxer = nil, nil
        R.format = "m4a"
        R.infoOpus = "Opus tidak didukung, memakai M4A"
      end
    end
    if R.format == "m4a" then
      R.path = namaUnik(dasar, ".m4a")
      siapkanEncoder(R, "m4a")
    end
  end

  if not modeTes then
    tulisTeks(FILE_STATUS, "format=" .. R.format .. "\npath=" .. R.path .. "\nsr=" .. R.sr
      .. "\nch=" .. R.ch .. "\n", false)
  end

  R.buf = byte[CHUNK]
  R.buf2 = byte[CHUNK]
  R.bufMon = byte[16384]
  R.bb = ByteBuffer.wrap(R.buf).order(ByteOrder.LITTLE_ENDIAN)
  R.am = service.getSystemService(Context.AUDIO_SERVICE)

  R.rec.startRecording()
  if R.rec.getRecordingState() ~= AudioRecord.RECORDSTATE_RECORDING then
    error("Mikrofon menolak merekam. Mungkin sedang dipakai aplikasi lain")
  end

  -- Catat mik yang benar-benar dipakai, dibaca dari jalur Android (bukan tebakan)
  if not R.tes then
    pcall(function()
      local d = R.rec.getRoutedDevice()
      if d then
        local t = bulat(d.getType())
        if t == 3 or t == 4 or t == 11 or t == 12 or t == 22 then R.mikNyata = "mik eksternal"
        elseif t == 7 then R.mikNyata = "mik Bluetooth"
        else R.mikNyata = "mik HP" end
      end
    end)
    catatLog("Mik aktif saat merekam: " .. tostring(R.mikNyata or "?") .. " (diminta " .. tostring(R.mikMinta) .. ")")
  end

  -- Tetap merekam saat layar mati
  pcall(function()
    local pm = service.getSystemService(Context.POWER_SERVICE)
    R.wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "PerekamBangJoni:rekam")
    R.wl.acquire(6 * 3600 * 1000)
  end)
end

-- =====================================================
-- NARASI TTS BERSIH OTOMATIS
-- Membaca teks item yang sedang difokus Jieshuo, mengubahnya jadi
-- suara TTS bersih (synthesizeToFile), lalu dicampur ke rekaman oleh
-- pengolah (R.olah.narasiTambahWav) tanpa lewat speaker.
-- =====================================================
local FOCUS_ACCESSIBILITY = 2

-- Label langsung sebuah node (teks dulu, lalu keterangan).
local function labelNode(n)
  local t = n.getText()
  if t then t = tostring(t) else t = "" end
  if t ~= "" then return t end
  local d = n.getContentDescription()
  if d then d = tostring(d) else d = "" end
  return d
end

-- Apakah label itu cuma soal foto/gambar (supaya tak menenggelamkan nama).
local function labelFotoSaja(s)
  local b = s:lower()
  if b:find("profile photo", 1, true) or b:find("profile picture", 1, true) then return true end
  if b:find("^foto") or b:find("^gambar") or b:find("^photo") or b:find("^image") or b:find("^avatar") then return true end
  return false
end

-- Susun isi lengkap item yang disorot dari seluruh anak-anaknya,
-- seperti pembaca layar membacakan satu baris utuh.
local function susunTeksNode(fn)
  local potongan = {}
  local function jelajah(n, lvl)
    if n == nil or lvl > 5 then return end
    local s = labelNode(n)
    if s ~= "" then potongan[#potongan + 1] = s end
    local cc = tonumber(tostring(n.getChildCount())) or 0
    if cc > 24 then cc = 24 end
    for i = 0, cc - 1 do
      local ok, anak = pcall(function() return n.getChild(i) end)
      if ok then jelajah(anak, lvl + 1) end
    end
  end
  pcall(function() jelajah(fn, 0) end)
  if #potongan == 0 then return nil end
  -- Kalau ada beberapa bagian, buang label foto murni supaya nama menonjol.
  if #potongan > 1 then
    local saring = {}
    for _, s in ipairs(potongan) do if not labelFotoSaja(s) then saring[#saring + 1] = s end end
    if #saring > 0 then potongan = saring end
  end
  -- Buang pengulangan berurutan.
  local rapi = {}
  for _, s in ipairs(potongan) do if s ~= rapi[#rapi] then rapi[#rapi + 1] = s end end
  return table.concat(rapi, ", ")
end

-- Teks item yang sedang disorot Jieshuo, dari jendela mana pun (termasuk
-- popup/menu melayang), disusun utuh. Atau nil.
local function narasiAmbilTeks(R)
  local hasil
  pcall(function()
    local fn = nil
    -- 1) jendela aktif lebih dulu (kasus paling umum, paling murah)
    local root = service.getRootInActiveWindow()
    if root ~= nil then fn = root.findFocus(FOCUS_ACCESSIBILITY) end
    -- 2) kalau sorotan ada di jendela lain (popup, menu, lapisan melayang)
    if fn == nil then
      local ws = service.getWindows()
      if ws ~= nil then
        local n = tonumber(tostring(ws.size())) or 0
        for i = 0, n - 1 do
          local ok, f = pcall(function()
            local w = ws.get(i)
            local r = w and w.getRoot()
            return r and r.findFocus(FOCUS_ACCESSIBILITY)
          end)
          if ok and f ~= nil then fn = f; break end
        end
      end
    end
    if fn == nil and root ~= nil then fn = root.findFocus(1) end
    if fn == nil then return end
    local paket = fn.getPackageName()
    paket = paket and tostring(paket) or ""
    -- Lewati menu Jieshuo sendiri kecuali diizinkan
    if paket == "com.nirenr.talkman" and not (R and R.narasiMenu) then return end
    hasil = susunTeksNode(fn)
  end)
  return hasil
end

-- Rapikan teks: buang spasi berlebih dan teks bantuan gerakan Jieshuo.
local function narasiBersih(teks)
  if not teks then return nil end
  teks = tostring(teks):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if teks == "" then return nil end
  if teks:find("ucapkan nama kontak", 1, true) or teks:find("ucapkan putar", 1, true)
    or teks:find("ucapkan saran", 1, true) then return nil end
  if #teks > 200 then teks = teks:sub(1, 200) end
  return teks
end

-- Ubah teks jadi WAV bersih lalu serahkan ke pengolah untuk dicampur.
local function narasiUcap(R, teks)
  if not (REK.R == R and R.hidup and R.olah and R.narasi) then return end
  local s = R.s
  local mesin = s.ttsMesin
  if mesin == "jieshuo" then mesin = "bawaan" end
  local okT, t, siap = pcall(ambilTTS, mesin)
  if not okT or not siap then return end
  pcall(function()
    t.setSpeechRate((tonumber(s.ttsCepat) or 1) + 0.0)
    t.setPitch((tonumber(s.ttsNada) or 1) + 0.0)
    if s.ttsSuara and s.ttsSuara ~= "otomatis" then
      local v = cariSuara(t, mesin, s.ttsSuara)
      if v then t.setVoice(v) else t.setLanguage(Locale("id", "ID")) end
    else
      t.setLanguage(Locale("id", "ID"))
    end
  end)
  REK.narasiNomor = (REK.narasiNomor or 0) + 1
  local idn = REK.narasiNomor
  local path = FOLDER_DATA .. "/narasi" .. (idn % 5) .. ".wav"
  pcall(function() File(path).delete() end)
  local Bundle = luajava.bindClass("android.os.Bundle")
  local b = Bundle()
  local t0 = System.currentTimeMillis()
  local okS = pcall(function() t.synthesizeToFile(teks, b, File(path), "narasi" .. idn) end)
  if not okS then return end
  -- Tunggu berkas selesai ditulis (ukuran berhenti bertambah), lalu serahkan.
  -- Pemeriksaan lebih gesit supaya narasi cepat muncul.
  local coba, ukuranLalu = 0, -1
  local function serahkan()
    pcall(function() R.olah.narasiTambahWav(path) end)
    R.narasiLatSum = (R.narasiLatSum or 0) + (System.currentTimeMillis() - t0)
    R.narasiLatN = (R.narasiLatN or 0) + 1
  end
  local function cek()
    if not (REK.R == R and R.hidup and R.narasi) then return end
    local f = File(path)
    local ada = f.exists()
    local uk = ada and (tonumber(tostring(f.length())) or 0) or 0
    if ada and uk > 44 and uk == ukuranLalu then
      serahkan(); return
    end
    ukuranLalu = uk
    coba = coba + 1
    if coba < 70 then nanti(50, cek)
    elseif ada and uk > 44 then serahkan() end
  end
  nanti(60, cek)
end

-- Gelung pengintai: tiap 180 ms, kalau fokus pindah ke teks baru, narasikan.
-- Mode potong: begitu fokus pindah, antrean lama dibuang dulu supaya narasi
-- selalu mengikuti posisi terkini dan tidak tertinggal.
local function jalankanNarasi(R)
  R.narasiTerakhir = nil
  R.narasiLatSum = 0
  R.narasiLatN = 0
  local function putar()
    if REK.R ~= R or not R.hidup or not R.narasi then return end
    if not (R.jeda or R.jedaTelepon) then
      local teks = narasiBersih(narasiAmbilTeks(R))
      if teks and teks ~= R.narasiTerakhir then
        R.narasiTerakhir = teks
        if R.narasiGaya == "potong" then pcall(function() R.olah.narasiKosong() end) end
        pcall(narasiUcap, R, teks)
      end
    end
    nanti(180, putar)
  end
  nanti(250, putar)
end

mulaiRekam = function(s, modeTes)
  if REK.aktif then return end
  aturGetar(s)
  if not REK.handler then REK.handler = Handler(Looper.getMainLooper()) end
  local ch = (s.saluran == "stereo" or s.duamik == "1") and 2 or 1
  local R = {
    s = s, tes = modeTes and true or false, kal = (modeTes == "kal"),
    sr = SAMPLE_RATE, ch = ch, bpd = SAMPLE_RATE * ch * 2, chIn = ch, bpdIn = SAMPLE_RATE * ch * 2,
    dengarVol = (not modeTes) and VOLUME_DENGAR[s.dengar] or nil,
    interval = ((not modeTes) and VOLUME_DENGAR[s.dengar]) and 10 or 40,
    format = modeTes and "wav" or s.format, ditulis = 0, ditulisOlah = 0, tanda = {},
    jeda = false, jedaTelepon = false, hidup = true,
    jendela = 0, puncak = 0, klip = 0, detikNol = 0, detikPelan = 0,
    bisuTerakhir = 0, peringatTerakhir = 0, pengingatBerikut = 900,
    cekMs = 0, memMs = 0, flushMs = 0, jedaIngat = 0,
    dibaca = 0, jumKuadrat = 0, jumSampel = 0, menitKe = 0,
    mnt = { detik = 0, jumDb = 0, puncak = 0, klip = 0, hening = 0, jeda = 0 },
  }
  local ok, err = pcall(siapkan, R, s, modeTes)
  if not ok then
    bersihkanGagal(R)
    gagal("Rekaman gagal dimulai", err)
    return
  end
  R.mulaiMs = System.currentTimeMillis()
  pcall(function() R.pm = service.getSystemService(Context.POWER_SERVICE) end)
  REK.R = R
  REK.aktif = true
  jalankanDetak(R)

  if modeTes then
    -- Saat tes, tidak ada suara TTS supaya pengolah bisa belajar dari bising ruangan.
    -- Bunyi tanda di awal tidak ikut direkam.
    R.buangSampaiMs = System.currentTimeMillis() + 600
    if s.suara == "1" then pcall(function() service.playSoundGestureBegin() end) end
    getar()
    catatLog(R.kal and "Mulai kalibrasi pengunci suara dekat" or "Mulai tes bandingkan")
    return
  end
  local teks = "Mulai merekam"
  local mikKata = R.mikNyata
  if not mikKata then
    if R.mikMinta == "bluetooth" then mikKata = "mik Bluetooth"
    elseif R.mikLuar then mikKata = "mik eksternal"
    else mikKata = "mik HP" end
  end
  teks = teks .. ", memakai " .. mikKata
  if R.mikKosong == "eksternal" then teks = teks .. ", mik eksternal tidak ditemukan" end
  if R.infoOpus then teks = teks .. ". " .. R.infoOpus end
  if R.infoOlah then teks = teks .. ". " .. R.infoOlah end
  if R.infoMentah then teks = teks .. ". " .. R.infoMentah end
  if R.infoKunci then teks = teks .. ". " .. R.infoKunci end
  if s.narasi == "hidup" then teks = teks .. ". Narasi bersih menyala, sebaiknya pakai earphone" end
  if R.dengarVol then
    local j = jenisEarphone(R.am)
    teks = teks .. (j and (", dengar langsung lewat earphone " .. j) or ". Dengar langsung menunggu earphone")
  end
  if R.infoEfek and (modeTes or not REK.sudahInfoEfek) then
    teks = teks .. ". " .. R.infoEfek
    REK.sudahInfoEfek = true
  end
  -- Ucapan dan bunyi tanda selesai dulu, baru suara mulai disimpan.
  -- Plugin menunggu mesin TTS benar-benar selesai berbicara.
  R.buangSampaiMs = System.currentTimeMillis() + 60000
  nanti(350, function()
    if not (REK.R == R and R.hidup) then return end
    ucapkanLaluTunggu(teks, function()
      if REK.R == R and R.hidup then
        if s.suara == "1" then pcall(function() service.playSoundGestureBegin() end) end
        getar()
        R.buangSampaiMs = System.currentTimeMillis() + 500
        catatLog("Suara mulai disimpan setelah pemberitahuan selesai")
        if s.narasi == "hidup" then
          if R.olah then
            R.narasi = true
            R.narasiMenu = (s.narasiMenu == "1")
            R.narasiGaya = s.narasiGaya or "potong"
            pcall(function() R.olah.narasiReset() end)
            jalankanNarasi(R)
            catatLog("Narasi TTS bersih otomatis dimulai" .. (R.narasiMenu and " (menu Jieshuo ikut)" or ""))
          else
            catatLog("Narasi bersih diminta tapi pengolah suara tidak aktif, narasi dilewati")
          end
        end
      end
    end)
  end)

  -- Catatan lengkap untuk laporan (tanpa nama file)
  local nomor = (tonumber(((bacaTeks(FILE_NOMOR) or ""):match("%d+")) or "") or 0) + 1
  pcall(tulisTeks, FILE_NOMOR, tostring(nomor), false)
  R.nomor = nomor
  local efekAktif = {}
  for _, e in ipairs(R.efek or {}) do
    local okN, nm = pcall(function() return e.getClass().getSimpleName() end)
    table.insert(efekAktif, okN and tostring(nm) or "efek")
  end
  catatLog(string.format("Mulai rekaman nomor %d: format %s, kualitas %s, rekam %s, simpan %s, mikrofon %s%s%s, dengar langsung %s, efek bawaan aktif: %s",
    nomor, (R.mp3 and "mp3 (direkam WAV dulu)" or R.format), s.kualitas, R.chIn == 2 and "stereo" or "mono", R.ch == 2 and "stereo" or "mono", s.mik,
    R.mikLuar and " (eksternal terpakai)" or "", R.mikMentah and " (mentah)" or "", s.dengar,
    #efekAktif > 0 and table.concat(efekAktif, ", ") or "tidak ada"))
  if s.olah == "1" then
    if R.olah then
      catatLog(string.format("Pengolah suara aktif: gaya %s, bising %s, dengung %s, jelas %s, bass %s, treble %s, desis %s, kunci %s%s, jarak %s, utamakan suara manusia %s, dua mikrofon %s, ratakan %s, penguat %s, mode air %s, neural rekam %s",
        s.gaya, s.bising, s.dengung, s.jelas, s.bass, s.treble, s.desis, s.kunci .. " " .. tostring(s.kunciKuat),
        (R.infoKunci and (" (" .. R.infoKunci:gsub(" untuk .*", ""):gsub("Memakai kalibrasi .*", "memakai kalibrasi tempat") .. (R.nomorTempat and (", tempat nomor " .. R.nomorTempat) or "") .. ")") or ""),
        tostring(s.jarakMasuk), s.suaraOrang == "1" and "hidup" or "mati",
        s.duamik, s.ratakan, s.penguat, tostring(s.air), tostring(s.neuralRekam)))
      do
        local ef = {}
        for _, e in ipairs({ { "eqVok", "eq-vokal" }, { "kompVok", "kompresor" }, { "hangat", "kehangatan" },
          { "chorus", "chorus" }, { "gJumlah", "gaung" }, { "gPanjang", "panjang gaung" }, { "gJeda", "jeda gaung" },
          { "eJumlah", "gema" }, { "lebar", "pelebar" } }) do
          local v = s[e[1]] or "0"; if (tonumber(v) or 0) > 0 then ef[#ef + 1] = e[2] .. " " .. v .. "%" end
        end
        if #ef > 0 then catatLog("Preset efek: " .. tostring(s.presetCantik or "sendiri") .. ". Aktif: " .. table.concat(ef, ", ")) end
      end
    end
  else
    catatLog("Pengolah suara dimatikan di pengaturan")
  end
  pcall(function()
    local bm = service.getSystemService(Context.BATTERY_SERVICE)
    R.bateraiAwal = bm.getIntProperty(4)
    catatLog("Baterai saat mulai: " .. tostring(R.bateraiAwal) .. "%, hemat baterai " ..
      (R.pm.isPowerSaveMode() and "MENYALA" or "mati"))
  end)
end

-- =====================================================
-- SETELAH MEREKAM
-- =====================================================
local function tulisTanda(R, path)
  if #R.tanda == 0 then return end
  R.tandaPath = tanpaEkstensi(path) .. " - tanda.txt"
  local t = { "Tanda bagian penting dalam " .. File(path).getName(), "" }
  for i, d in ipairs(R.tanda) do
    t[#t + 1] = "Tanda " .. i .. ": " .. formatJam(d) .. ", " .. formatDurasi(d)
  end
  pcall(tulisTeks, R.tandaPath, table.concat(t, "\n") .. "\n", false)
end

local function selesaiAkhir(R)
  pcall(function() MediaScannerConnection.scanFile(service, String{ R.akhirPath }, nil, nil) end)
  local f = File(R.akhirPath)
  if R.s.suara == "1" then
    pcall(function() service.playSoundGestureEnd() end)
    getar()
  end
  local teks = "Rekaman selesai"
  if R.s.bacakan == "1" then
    teks = teks .. ", " .. formatDurasi(R.ditulis / R.bpd) .. ", " .. formatUkuran(f.length())
  end
  if #R.tanda > 0 then teks = teks .. ", " .. #R.tanda .. " tanda" end
  bicara(teks .. ".")
  pcall(function()
    local wall = ((R.berhentiMs or System.currentTimeMillis()) - R.mulaiMs) / 1000
    local tersendat = math.max(0, wall - R.dibaca / R.bpdIn)
    local t = string.format("Selesai rekaman nomor %s: alasan %s, durasi %s, ukuran %s, tersendat %.1f detik, %d tanda",
      tostring(R.nomor), R.alasan or "manual", formatDurasi(R.ditulis / R.bpd), formatUkuran(f.length()), tersendat, #R.tanda)
    if R.olah then
      local d = math.max(1, R.olah.stat("detik"))
      t = t .. string.format(", beban pengolah %.1f ms per detik, bising dikurangi rata-rata %.1f dB, pengunci menutup %.0f%%",
        R.olah.stat("beban_ms") / d, -R.olah.stat("bising_db"), R.olah.stat("tutup_persen"))
    end
    catatLog(t)
    if R.narasi and R.olah then
      pcall(function()
        local masuk = R.olah.narasiStatMasuk()
        local dipotong = R.olah.narasiStatDipotong()
        local maxa = R.olah.narasiStatMaxAntre()
        local lat = (R.narasiLatN and R.narasiLatN > 0) and (R.narasiLatSum / R.narasiLatN / 1000) or 0
        catatLog(string.format("Narasi: %d kalimat dicampur, rata-rata jeda buat suara %.2f detik, antrean terpanjang %d, dipotong %d",
          masuk, lat, maxa, dipotong))
      end)
    end
    if R.olah then
      pcall(function()
        local n = R.olah.stat("profil_n")
        if n and n >= 20 then
          local lantai = R.olah.stat("profil_lantai_db")
          local rd = R.olah.stat("profil_rendah_db")
          local tg = R.olah.stat("profil_tengah_db")
          local ti = R.olah.stat("profil_tinggi_db")
          local su = R.olah.stat("profil_suara_db")
          local ubah = R.olah.stat("profil_ubah_db")
          -- Kenali jenis bunyi dari bentuk pita bising
          local jenis
          if rd >= tg + 5 and rd >= ti + 8 then jenis = "deru rendah, seperti kipas, AC, atau mesin"
          elseif ti >= tg + 4 and ti >= rd + 4 then jenis = "desis tinggi"
          elseif math.max(rd, tg, ti) - math.min(rd, tg, ti) <= 10 then jenis = "desau lebar, seperti air mengalir atau kerumunan"
          else jenis = "campuran" end
          local sifat = (ubah and ubah >= 2) and "berubah-ubah" or "tetap"
          local pisah = (su > -120 and tg > -120) and string.format(", suara di atas bising %.0f dB", su - tg) or ""
          catatLog(string.format(
            "Profil bunyi: lantai bising %.0f dB; bising rendah %.0f, tengah %.0f, tinggi %.0f dB; jenis %s; sifat %s%s",
            lantai, rd, tg, ti, jenis, sifat, pisah))
        end
      end)
    end
    local bm = service.getSystemService(Context.BATTERY_SERVICE)
    catatLog("Baterai saat selesai: " .. tostring(bm.getIntProperty(4)) .. "%")
  end)
  if R.s.perbarui == "1" then nanti(4000, function() REK.cekHarian(false) end) end
  if R.s.bagikan == "1" then
    if kirimBagikan then kirimBagikan(R.akhirPath) else pcall(function() service.shareFile(R.akhirPath) end) end
  elseif R.s.olah == "1" and R.s.rapi ~= "jangan" and R.akhirPath and File(R.akhirPath).exists() then
    -- Tawarkan merapikan dulu; tawaran Bagikan menyusul di dalam alur itu, dibersihkan atau tidak
    local jeda = R.s.rapi == "otomatis" and 1800 or 2600
    nanti(jeda, function()
      if tawarkanRapi then tawarkanRapi(R.akhirPath, R.s, nil) end
    end)
  elseif R.akhirPath and File(R.akhirPath).exists() then
    -- Tidak ada tawaran rapikan, tetapi tawaran Bagikan tetap muncul
    if tawarkanBagikan then tawarkanBagikan(R.akhirPath) end
  end
end

local function tanyaNama(R)
  local ids = {}
  local d = LuaDialog(CTX)
  d.View = loadlayout({ LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
    { EditText, id = "et", hint = "Nama rekaman, misalnya Kajian Siak", layout_width = "fill", singleLine = true },
    { Button, id = "bOk", text = "Simpan nama", layout_width = "fill" },
    { Button, id = "bLewati", text = "Pakai nama tanggal", layout_width = "fill" },
  }, ids)
  d.setTitle("Beri nama rekaman")
  pcall(function() d.setCancelable(false) end)
  ids.bOk.onClick = function()
    d.hide()
    local nama = tostring(ids.et.getText())
    nama = nama:gsub('[\\/:%*%?"<>|]', ""):gsub("^%s+", ""):gsub("%s+$", "")
    if nama ~= "" then
      local ext = ekstensi(R.akhirPath)
      local baru = namaUnik(nama, ext)
      if File(R.akhirPath).renameTo(File(baru)) then
        if R.tandaPath then
          local tandaBaru = tanpaEkstensi(baru) .. " - tanda.txt"
          pcall(function() File(R.tandaPath).renameTo(File(tandaBaru)) end)
        end
        R.akhirPath = baru
      else
        bicara("Nama gagal diganti, memakai nama tanggal.")
      end
    end
    selesaiAkhir(R)
  end
  ids.bLewati.onClick = function()
    d.hide()
    selesaiAkhir(R)
  end
  d.show()
end

local function putarFile(path, pengantar, lalu)
  bicara(pengantar)
  nanti(2200, function()
    local mp = MediaPlayer()
    mp.setDataSource(path)
    mp.prepare()
    mp.setOnCompletionListener(MediaPlayer.OnCompletionListener{ onCompletion = function(m)
      pcall(function() m.release() end)
      REK.mpTes = nil
      nanti(600, lalu)
    end })
    REK.mpTes = mp
    mp.start()
  end)
end

-- Mengukur tingkat bising saat diam di file WAV tes: persentil 20 dari potongan 0,25 detik,
-- melewati 1 detik pertama. Lebih jujur daripada mengambil titik paling sunyi.
local function ukurLantai(path, R, ch)
  local blok = (SAMPLE_RATE // 4) * 2 * ch
  local raf = RandomAccessFile(path, "r")
  local buf = byte[blok]
  raf.seek(44 + SAMPLE_RATE * 2 * ch)
  local daftar = {}
  while true do
    local n = raf.read(buf, 0, blok)
    if n < blok then break end
    daftar[#daftar + 1] = R.olah.rmsDb(buf, n)
  end
  raf.close()
  if #daftar == 0 then return nil end
  table.sort(daftar)
  return daftar[math.max(1, math.ceil(#daftar * 0.2))]
end

local function putarTes(R)
  local hasilUkur = nil
  if R.rafOlah and R.olah then
    pcall(function()
      local a = ukurLantai(FILE_TES, R, R.chRaf)
      local b = ukurLantai(FILE_TES_OLAH, R, R.ch)
      if a and b then
        local kurang = a - b
        hasilUkur = string.format("Bising saat diam sebelum diolah %.0f dB, sesudah %.0f dB, ", a, math.max(b, -90)) ..
          (kurang > 40 and "berkurang lebih dari 40 dB." or string.format("berkurang %.0f dB.", kurang))
        catatLog("Tes bandingkan: " .. hasilUkur)
      end
    end)
  end
  local tm = R.tesMax or 0
  local vonis
  if tm < 700 then vonis = "Level suara sangat pelan, dekatkan HP ke sumber suara."
  elseif tm < 3000 then vonis = "Level suara pelan, dekatkan HP sedikit."
  elseif tm < 20000 then vonis = "Level suara bagus."
  elseif tm < 31000 then vonis = "Level suara kuat tapi masih aman."
  else vonis = "Level suara terlalu keras, jauhkan HP sedikit." end
  local function selesaiTes()
    hapus(FILE_TES)
    hapus(FILE_TES_OLAH)
    bicara(vonis .. " " .. (hasilUkur and (hasilUkur .. " ") or "") .. "Tes selesai. Membuka pengaturan.")
    nanti(hasilUkur and 7000 or 2000, function() bukaPengaturan() end)
  end
  if R.rafOlah then
    putarFile(FILE_TES, "Sebelum diolah.", function()
      putarFile(FILE_TES_OLAH, "Sesudah diolah.", selesaiTes)
    end)
  else
    putarFile(FILE_TES, "Hasil tes, tanpa pengolah suara.", selesaiTes)
  end
end

-- Membaca tingkat suara per 0,1 detik dari file WAV
local function bacaTingkat(path, ch)
  local blok = (SAMPLE_RATE // 10) * 2 * ch
  local raf = RandomAccessFile(path, "r")
  raf.seek(44)
  local buf = byte[blok]
  local bb = ByteBuffer.wrap(buf).order(ByteOrder.LITTLE_ENDIAN)
  local hasil = {}
  while true do
    local n = raf.read(buf, 0, blok)
    if n < blok then break end
    local jk, js = 0, 0
    for i = 0, n - 2, 16 do
      local v = bb.getShort(i)
      jk = jk + v * v
      js = js + 1
    end
    hasil[#hasil + 1] = 10 * math.log(jk / js / 1073741824 + 1e-12, 10)
  end
  raf.close()
  return hasil
end

local function persentil(t, p)
  local c = {}
  for i, v in ipairs(t) do c[i] = v end
  table.sort(c)
  if #c == 0 then return nil end
  return c[math.max(1, math.ceil(#c * p))]
end

-- Menyimpan hasil kalibrasi (angka batas atau "otomatis") + profil setelan untuk sebuah tempat
local function simpanKalibrasiTempat(nilaiDb, profil, lalu)
  local lat, lon, alasan = lokasiSekarang()
  local daftar = bacaTempat()
  local iDekat = lat and cariTempat(daftar, lat, lon) or nil
  local function tulis(nama)
    nama = (nama or ""):gsub("[|\n]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if nama == "" then nama = "Tempat " .. (#daftar + 1) end
    local rec
    if iDekat then rec = daftar[iDekat] else rec = { }; daftar[#daftar + 1] = rec end
    rec.nama = nama; rec.lat = lat; rec.lon = lon; rec.db = nilaiDb
    if profil then
      rec.bising = profil.bising; rec.dengung = profil.dengung; rec.jelas = profil.jelas
      rec.air = profil.air; rec.desis = profil.desis; rec.penguat = profil.penguat
    end
    pcall(simpanTempat, daftar)
    local st = muatSetelan()
    st.kunci = "kalibrasi"
    if nilaiDb ~= "otomatis" then st.kunciDb = nilaiDb end
    st.kunciTempat = nama
    st.olah = "1"
    if profil then
      st.gaya = "sendiri"
      st.bising = profil.bising; st.dengung = profil.dengung; st.jelas = profil.jelas
      if profil.air then st.air = profil.air end
      if profil.desis then st.desis = profil.desis end
      if profil.penguat then st.penguat = profil.penguat end
    end
    pcall(simpanSetelan, st)
    catatLog("Kalibrasi disimpan untuk sebuah tempat" .. (lat and ", dengan lokasi" or ", tanpa lokasi (" .. tostring(alasan) .. ")"))
    local info = ""
    if not lat then
      info = alasan == "izin" and " Lokasi tidak bisa dipakai karena Jieshuo belum diberi izin lokasi. Kalibrasi ini dipakai di mana saja sampai Abang kalibrasi lagi." or
        " Lokasi HP belum diketahui, nyalakan lokasi lalu kalibrasi ulang supaya tempat ini dikenali otomatis."
    end
    lalu("Disimpan untuk " .. nama .. "." .. info)
  end
  local ids = {}
  local d = LuaDialog(CTX)
  d.View = loadlayout({ LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
    { EditText, id = "et", hint = "Nama tempat, misalnya Masjid Raya Siak", layout_width = "fill", singleLine = true },
    { Button, id = "bOk", text = "Simpan tempat", layout_width = "fill" },
  }, ids)
  if iDekat then pcall(function() ids.et.setText(daftar[iDekat].nama) end) end
  d.setTitle(iDekat and "Perbarui tempat ini" or "Beri nama tempat ini")
  pcall(function() d.setCancelable(false) end)
  ids.bOk.onClick = function()
    d.hide()
    local ok, err = pcall(tulis, tostring(ids.et.getText()))
    if not ok then gagal("Tempat gagal disimpan", err) end
  end
  d.show()
end

-- Membaca potongan byte mentah dari file WAV, untuk analisa frekuensi
local function segBytes(path, ch, fromSec, toSec)
  local bpf = 2 * ch
  local raf = RandomAccessFile(path, "r")
  raf.seek(44 + math.floor(fromSec * SAMPLE_RATE) * bpf)
  local len = math.floor((toSec - fromSec) * SAMPLE_RATE) * bpf
  local buf = byte[len]
  local n = raf.read(buf, 0, len)
  raf.close()
  return buf, (n and n > 0) and n or 0
end

-- Kalibrasi pintar: dengarkan tempat (mentah) lalu pilih setelan yang cocok
local function analisaProfil(R)
  if not R.olah or not File(FILE_TES).exists() then return nil end
  local ch = R.chRaf or 1
  local ok, profil, desc = pcall(function()
    local dBuf, dN = segBytes(FILE_TES, ch, 1.0, 4.8)
    local sBuf, sN = segBytes(FILE_TES, ch, 5.5, 14.8)
    if dN < 2000 or sN < 2000 then return nil end
    local nAll  = R.olah.bandDb(dBuf, dN, SAMPLE_RATE, ch, 20, 16000)
    local nLow  = R.olah.bandDb(dBuf, dN, SAMPLE_RATE, ch, 80, 300)
    local nHigh = R.olah.bandDb(dBuf, dN, SAMPLE_RATE, ch, 1500, 6000)
    local vLow  = R.olah.bandDb(sBuf, sN, SAMPLE_RATE, ch, 160, 500)
    local vPres = R.olah.bandDb(sBuf, sN, SAMPLE_RATE, ch, 2000, 4000)
    local bising = nAll > -40 and "kuat" or (nAll > -50 and "sedang" or "ringan")
    local dengung = (nLow - nHigh) > 12 and "kuat" or "ringan"
    local selPres = vLow - vPres
    local jelas = selPres > 16 and "kuat" or (selPres > 8 and "sedang" or "mati")
    -- Bising lebar terus-menerus (air/kerumunan): energi tinggi tidak jauh di bawah rata-rata
    local lebar = nHigh >= nAll - 14
    local air = (lebar and nAll > -40) and "penuh" or (lebar and nAll > -48 and "sedang" or (lebar and nAll > -54 and "ringan" or "mati"))
    -- Desis frekuensi tinggi
    local desis = nHigh > -42 and "kuat" or (nHigh > -52 and "ringan" or "mati")
    catatLog(string.format("Kalibrasi pintar: bising %.0f dB (rendah %.0f, tinggi %.0f), suara rendah %.0f presence %.0f. Pilih peredam %s, gemuruh %s, penjernih %s, air %s, desis %s",
      nAll, nLow, nHigh, vLow, vPres, bising, dengung, jelas, air, desis))
    local ramai = nAll > -40 and "Tempat ramai" or (nAll > -50 and "Tempat agak ramai" or "Tempat cukup tenang")
    local gem = dengung == "kuat" and "banyak gemuruh rendah" or "bising cukup rata"
    local terang = jelas == "kuat" and "suara agak ngebas" or (jelas == "sedang" and "suara normal" or "suara sudah terang")
    local airTxt = air ~= "mati" and (", ada bising lebar seperti air, mode air " .. air) or ""
    local d = ramai .. ", " .. gem .. ", " .. terang .. airTxt ..
      ". Saya setel peredam " .. bising .. ", pemotong gemuruh " .. dengung .. ", penjernih " .. jelas ..
      (air ~= "mati" and (", mode air " .. air) or "") .. (desis ~= "mati" and (", pengurang desis " .. desis) or "") .. "."
    return { bising = bising, dengung = dengung, jelas = jelas, air = air, desis = desis }, d
  end)
  if ok and profil then return profil, desc end
  return nil
end

local function selesaiKalibrasi(R)
  local pakaiOlah = R.rafOlah ~= nil and File(FILE_TES_OLAH).exists()
  local ok, lv = pcall(bacaTingkat, pakaiOlah and FILE_TES_OLAH or FILE_TES, pakaiOlah and R.ch or R.chRaf)
  local profil, descProfil = analisaProfil(R)
  hapus(FILE_TES)
  hapus(FILE_TES_OLAH)
  local diam, ucap = {}, {}
  if ok then
    for i, v in ipairs(lv) do
      local t = (i - 1) / 10
      if t >= 1.0 and t < 4.8 then diam[#diam + 1] = v end
      if t >= 5.5 then ucap[#ucap + 1] = v end
    end
  end
  local bising, suara = persentil(diam, 0.5), persentil(ucap, 0.8)
  local function kePengaturan(teks, lama)
    bicara(teks)
    nanti(lama or 8000, function() bukaPengaturan() end)
  end
  if not bising or not suara then
    gagal("Kalibrasi gagal", ok and "data suara kurang" or lv)
    nanti(4000, function() bukaPengaturan() end)
    return
  end
  local selisih = suara - bising
  catatLog(string.format("Kalibrasi %s: bising %.1f dB, suara bicara %.1f dB, selisih %.1f dB",
    pakaiOlah and "suara olahan" or "suara mentah", bising, suara, selisih))
  -- Kekerasan: setel penguat digital dari tingkat suara terukur (makin pelan, makin didorong)
  local penguat = suara < -30 and "9" or (suara < -26 and "6" or (suara < -22 and "3" or "0"))
  if profil then
    profil.penguat = penguat
    catatLog("Kalibrasi kekerasan: suara " .. string.format("%.0f", suara) .. " dB, penguat digital disetel ke " .. penguat)
  end
  -- Batas lebih dekat ke bising: 30 persen dari jarak bising ke suara
  local batas = bising + 0.3 * selisih
  local teksBatas = string.format("%.1f", batas)

  local function berhasil(catatan)
    REK.kalGagal = 0
    simpanKalibrasiTempat(teksBatas, profil, function(info)
      local extra = descProfil and (" " .. descProfil) or ""
      kePengaturan(string.format("Kalibrasi berhasil. Pengunci disetel ke %.0f dB.", batas) .. extra .. " " .. info .. (catatan or ""), 12000)
    end)
  end

  if selisih < 6 then
    REK.kalGagal = (REK.kalGagal or 0) + 1
    local saran = REK.kalGagal >= 2 and
      " Sudah dua kali belum berhasil. Tempat ini mungkin terlalu ramai, atau HP terlalu jauh. Sebaiknya pakai pengunci otomatis untuk tempat ini." or
      " Dekatkan HP ke sumber suara, atau bicara sedikit lebih keras."
    bicara(string.format("Kalibrasi belum berhasil. Suara bicara hanya %.0f dB di atas bising.", selisih) .. saran)
    nanti(REK.kalGagal >= 2 and 9000 or 6000, function()
      pilih("Kalibrasi belum berhasil", { "Ulangi kalibrasi", "Pakai pengunci otomatis untuk tempat ini", "Batal" }, function(i)
        if i == 1 then
          bicara("Diam 3 detik setelah bunyi, lalu bicara 7 detik.")
          nanti(4000, function() mulaiRekam(muatSetelan(), "kal") end)
        elseif i == 2 then
          REK.kalGagal = 0
          simpanKalibrasiTempat("otomatis", profil, function(info)
            local extra = descProfil and (" " .. descProfil) or ""
            kePengaturan("Pengunci otomatis dipakai untuk tempat ini." .. extra .. " " .. info, 10000)
          end)
        else
          bukaPengaturan()
        end
      end)
    end)
    return
  end
  if selisih < 10 then
    bicara(string.format("Selisih suara dan bising %.0f dB, hasilnya kurang tegas.", selisih))
    nanti(4000, function()
      pilih("Hasil kurang tegas", { "Ulangi dengan HP lebih dekat", "Simpan saja" }, function(i)
        if i == 1 then
          bicara("Diam 3 detik setelah bunyi, lalu bicara 7 detik.")
          nanti(4000, function() mulaiRekam(muatSetelan(), "kal") end)
        else
          berhasil()
        end
      end)
    end)
    return
  end
  berhasil()
end

-- Daftar tempat kalibrasi: kalibrasi ulang, ganti nama, hapus
local function bukaTempat()
  local daftar = bacaTempat()
  if #daftar == 0 then
    bicara("Belum ada tempat tersimpan. Tekan Kalibrasi pengunci di tempat Abang merekam.")
    nanti(5000, function() bukaPengaturan() end)
    return
  end
  local lat, lon = lokasiSekarang()
  local iDekat = lat and cariTempat(daftar, lat, lon) or nil
  local label = {}
  for i, t in ipairs(daftar) do
    label[i] = t.nama .. ", " .. (t.db == "otomatis" and "pengunci otomatis" or ("batas " .. t.db .. " dB")) ..
      (i == iDekat and ", Abang sedang di sini" or "") .. (t.lat and "" or ", tanpa lokasi")
  end
  pilih("Tempat kalibrasi", label, function(i)
    local t = daftar[i]
    pilih(t.nama, { "Pakai tempat ini sekarang", "Ganti nama", "Hapus tempat ini", "Kembali" }, function(j)
      if j == 1 then
        local st = muatSetelan()
        if t.db == "otomatis" then st.kunci = "otomatis" else st.kunci = "kalibrasi"; st.kunciDb = t.db end
        st.kunciTempat = t.nama
        pcall(simpanSetelan, st)
        bicara("Memakai " .. t.nama .. ".")
        nanti(2500, function() bukaPengaturan() end)
      elseif j == 2 then
        local ids = {}
        local d = LuaDialog(CTX)
        d.View = loadlayout({ LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
          { EditText, id = "et", text = t.nama, layout_width = "fill", singleLine = true },
          { Button, id = "bOk", text = "Simpan nama", layout_width = "fill" },
        }, ids)
        d.setTitle("Ganti nama tempat")
        ids.bOk.onClick = function()
          d.hide()
          local nama = tostring(ids.et.getText()):gsub("[|\n]", " "):gsub("^%s+", ""):gsub("%s+$", "")
          if nama ~= "" then t.nama = nama; pcall(simpanTempat, daftar) end
          bukaTempat()
        end
        d.show()
      elseif j == 3 then
        table.remove(daftar, i)
        pcall(simpanTempat, daftar)
        bicara("Tempat dihapus.")
        nanti(1500, bukaTempat)
      else
        bukaTempat()
      end
    end)
  end)
end

berhentiSimpan = function(alasan)
  local R = REK.R
  if not R or not R.hidup then return end
  R.alasan = alasan or "manual"
  hentikanMesin(R)
  REK.R = nil
  if R.kal then selesaiKalibrasi(R) return end
  if R.tes then putarTes(R) return end

  hapus(FILE_STATUS)
  if R.ditulis < R.bpd then
    hapus(R.path)
    hapus(FILE_CADANGAN)
    catatLog("Rekaman nomor " .. tostring(R.nomor) .. " terlalu pendek, tidak disimpan")
    bicara("Rekaman terlalu pendek, tidak disimpan.")
    return
  end

  local path = R.path
  if R.format == "m4a" then
    if R.muxOk then
      hapus(FILE_CADANGAN)
    else
      -- Penyimpanan M4A gagal, selamatkan dari cadangan AAC
      local alt = tanpaEkstensi(path) .. ".aac"
      hapus(path)
      File(FILE_CADANGAN).renameTo(File(alt))
      path = alt
      catatLog("M4A gagal ditutup, disimpan sebagai AAC")
    end
  end
  local function lanjut(p2)
    R.akhirPath = p2
    tulisTanda(R, p2)
    if R.s.nama == "1" then tanyaNama(R) else selesaiAkhir(R) end
  end

  -- Keluaran MP3: ubah WAV yang baru direkam menjadi MP3, sepotong-sepotong lewat handler
  -- supaya layar tidak beku. Kalau gagal, file tetap disimpan sebagai WAV.
  if R.mp3 and File(path).exists() and REK.handler then
    local wavPath = path
    local mp3path = tanpaEkstensi(wavPath) .. ".mp3"
    local kbps = R.mp3kbps or 128
    local p = R.olah
    if not p then local ok, inst = pcall(buatPengolah, R.s, R.ch, false); if ok then p = inst end end
    if not p then
      catatLog("MP3: pengolah belum siap, disimpan sebagai WAV")
      bicara("Pengolah belum siap, disimpan sebagai WAV.")
      lanjut(wavPath)
      return
    end
    local okM, err0 = pcall(function() return p.mp3Mulai(wavPath, mp3path, kbps) end)
    if not okM then err0 = "galat panggil: " .. tostring(err0) end
    if err0 ~= nil then
      catatLog("MP3 gagal disiapkan: " .. tostring(err0) .. ", disimpan sebagai WAV")
      bicara("Gagal menyiapkan MP3, disimpan sebagai WAV.")
      lanjut(wavPath)
      return
    end
    bicara("Mengubah ke MP3, mohon tunggu sebentar.")
    local function putaranMp3()
      local ok, kode = pcall(function() return p.mp3Langkah() end)
      if not ok then
        pcall(function() p.mp3Tutup() end)
        hapus(mp3path)
        catatLog("MP3 galat saat menyandi, disimpan sebagai WAV")
        bicara("Gagal mengubah ke MP3, disimpan sebagai WAV.")
        lanjut(wavPath)
        return
      end
      if kode ~= 0 then
        REK.handler.postDelayed(Runnable{ run = putaranMp3 }, 8)
        return
      end
      local g = nil
      pcall(function() g = p.mp3Galat() end)
      pcall(function() p.mp3Tutup() end)
      if g == nil and File(mp3path).exists() and File(mp3path).length() > 0 then
        hapus(wavPath)
        catatLog("Diubah ke MP3: " .. File(mp3path).getName() .. ", " .. File(mp3path).length() .. " byte")
        bicara("Selesai diubah ke MP3.")
        lanjut(mp3path)
      else
        hapus(mp3path)
        catatLog("MP3 gagal (" .. tostring(g) .. "), disimpan sebagai WAV")
        bicara("Gagal mengubah ke MP3, disimpan sebagai WAV.")
        lanjut(wavPath)
      end
    end
    REK.handler.postDelayed(Runnable{ run = putaranMp3 }, 8)
    return
  end

  lanjut(path)
end

local function batalkan()
  local R = REK.R
  if not R then return end
  R.batal = true
  hentikanMesin(R)
  hapus(R.path)
  hapus(FILE_CADANGAN)
  hapus(FILE_STATUS)
  REK.R = nil
  catatLog("Rekaman nomor " .. tostring(R.nomor) .. " dibatalkan dan dihapus oleh pengguna")
end

-- Memperbaiki rekaman yang terputus karena HP mati atau Jieshuo tertutup
local function pulihkan()
  local isi = bacaTeks(FILE_STATUS)
  if not isi then return end
  hapus(FILE_STATUS)
  local t = bacaKunci(isi)
  local hasil
  if t.format == "wav" and t.path and File(t.path).exists() then
    local raf = RandomAccessFile(t.path, "rw")
    local panjang = raf.length() - 44
    if panjang > 0 then
      raf.seek(0)
      raf.write(headerWav(panjang, tonumber(t.sr) or SAMPLE_RATE, tonumber(t.ch) or 1))
      hasil = t.path
    end
    raf.close()
  elseif t.format == "m4a" and t.path then
    local c = File(FILE_CADANGAN)
    if c.exists() and c.length() > 0 then
      local alt = tanpaEkstensi(t.path) .. ".aac"
      hapus(t.path)
      if c.renameTo(File(alt)) then hasil = alt end
    end
  elseif t.format == "opus" and t.path and File(t.path).exists() and File(t.path).length() > 1000 then
    hasil = t.path
  end
  if hasil then
    pcall(function() MediaScannerConnection.scanFile(service, String{ hasil }, nil, nil) end)
    bicara("Rekaman yang terputus sebelumnya sudah diselamatkan, " .. File(hasil).getName())
    catatLog("Dipulihkan: " .. hasil)
  else
    catatLog("Pemulihan: tidak ada yang bisa diselamatkan")
  end
end

-- =====================================================
-- PEMBERSIH DALAM (merapikan rekaman setelah selesai)
-- Decode berkas -> penghilang bising offline -> encode padat.
-- =====================================================
local EKS_AUDIO = { [".m4a"] = true, [".opus"] = true, [".wav"] = true, [".aac"] = true, [".mp3"] = true, [".ogg"] = true }
local BITRATE_RAPI = { hemat = 40000, sedang = 56000, jernih = 80000 }

local function pathBersih(path)
  -- Hasil bersih mengikuti jenis sumber: Opus/OGG tetap .ogg, selain itu .m4a
  local e = ekstensi(path)
  local ext = (e == ".opus" or e == ".ogg") and ".ogg" or ".m4a"
  return tanpaEkstensi(path) .. " bersih" .. ext
end

local function sudahBersih(path)
  return File(pathBersih(path)).exists()
end

local function dilewati(path)
  local isi = bacaTeks(FILE_LEWATI) or ""
  local nd = File(path).getName()
  for baris in (isi .. "\n"):gmatch("([^\n]*)\n") do
    if baris == nd then return true end
  end
  return false
end

local function tandaiLewati(path)
  pcall(tulisTeks, FILE_LEWATI, File(path).getName() .. "\n", true)
end

-- Memuat kelas pengolah dari dex (untuk membuat pembersih & jadikanMono)
local function muatKelasPengolah()
  if REK.pustaka then return REK.pustaka end
  local fAda = File(folderPustaka(), "pengolah.dex")
  local nomor = tonumber(((bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")) or "") or 0
  if not (fAda.exists() and fAda.length() > 0) or nomor < NOMOR_PENGOLAH_MIN then
    local siap = perbaruiPustaka(true)
    if not siap then return nil end
    nomor = tonumber(((bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")) or "") or 0
  end
  local props = System.getProperties()
  local kunciProp = "bangjoni.perekam.pengolah." .. nomor
  local kelas = props.get(kunciProp)
  if kelas == nil then
    local fDex = File(folderPustaka(), "pengolah.dex")
    fDex.setReadOnly()
    local loader = DexClassLoader(fDex.getAbsolutePath(), service.getCodeCacheDir().getAbsolutePath(), nil, service.getClassLoader())
    local okK, k = pcall(function() return loader.loadClass("bangjoni.suara.b" .. nomor .. ".Pengolah") end)
    if not okK then k = loader.loadClass("bangjoni.suara.Pengolah") end
    kelas = k
    props.put(kunciProp, kelas)
  end
  REK.pustaka = kelas
  REK.pustakaNomor = nomor
  return kelas
end

local function bersihkanTutup(C)
  pcall(function() C.dec.stop() end)
  pcall(function() C.dec.release() end)
  pcall(function() C.enc.stop() end)
  pcall(function() C.enc.release() end)
  pcall(function() C.mux.release() end)
  pcall(function() C.ex.release() end)
end

-- Satu putaran kerja: umpan decoder -> pembersih -> encoder -> muxer.
local function bersihLangkah(C)
  -- 1. Umpan extractor ke decoder, tarik PCM ke pembersih
  if not C.decEnd then
    for _ = 1, 50 do
      if not C.inEnd then
        local iidx = C.dec.dequeueInputBuffer(0)
        if iidx >= 0 then
          local ib = C.dec.getInputBuffer(iidx)
          local sz = C.ex.readSampleData(ib, 0)
          if sz < 0 then
            C.dec.queueInputBuffer(iidx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            C.inEnd = true
          else
            C.dec.queueInputBuffer(iidx, 0, sz, C.ex.getSampleTime(), 0)
            C.ex.advance()
          end
        end
      end
      local oidx = C.dec.dequeueOutputBuffer(C.dinfo, 0)
      if oidx >= 0 then
        local size = bulat(C.dinfo.size)
        local flags = bulat(C.dinfo.flags)
        if size > 0 and (flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 then
          local ob = C.dec.getOutputBuffer(oidx)
          local data = byte[size]
          ob.position(bulat(C.dinfo.offset))
          ob.get(data)
          local n = size
          if C.chIn == 2 then n = bulat(C.p.jadikanMono(data, size)) end
          C.pb.masuk(data, n)
        end
        C.dec.releaseOutputBuffer(oidx, false)
        if (flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) ~= 0 then C.decEnd = true end
      elseif oidx == MediaCodec.INFO_TRY_AGAIN_LATER then
        if C.inEnd then break end
      end
      if C.decEnd then break end
    end
  end
  -- 2. Kalau decoder habis, tutup pembersih sekali untuk mengeluarkan ekor
  if C.decEnd and not C.pbTutup then C.pb.tutup(); C.pbTutup = true end
  -- 3. Ambil hasil pembersih -> encoder
  while C.pb.tersedia() > 0 do
    local iidx = C.enc.dequeueInputBuffer(0)
    if iidx < 0 then break end
    local ib = C.enc.getInputBuffer(iidx)
    ib.clear()
    local cap = math.min(ib.remaining(), 16384)
    local got = C.pb.ambil(C.mono, cap)
    if got <= 0 then C.enc.queueInputBuffer(iidx, 0, 0, 0, 0); break end
    ib.put(C.mono, 0, got)
    local pts = (C.pts * 1000000) // (C.sr * 2)
    C.enc.queueInputBuffer(iidx, 0, got, pts, 0)
    C.pts = C.pts + got
  end
  -- 4. Kalau semua sumber habis, kirim tanda akhir ke encoder sekali
  if C.pbTutup and C.pb.tersedia() <= 0 and not C.encInEnd then
    local iidx = C.enc.dequeueInputBuffer(0)
    if iidx >= 0 then
      C.enc.queueInputBuffer(iidx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
      C.encInEnd = true
    end
  end
  -- 5. Tarik hasil encoder -> muxer
  while true do
    local oidx = C.enc.dequeueOutputBuffer(C.info, 0)
    if oidx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED then
      C.track = C.mux.addTrack(C.enc.getOutputFormat())
      C.mux.start()
      C.muxMulai = true
    elseif oidx >= 0 then
      local size = bulat(C.info.size)
      local flags = bulat(C.info.flags)
      if size > 0 and (flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 and C.muxMulai then
        local ob = C.enc.getOutputBuffer(oidx)
        C.mux.writeSampleData(C.track, ob, C.info)
        C.outBytes = C.outBytes + size
      end
      C.enc.releaseOutputBuffer(oidx, false)
      if (flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) ~= 0 then C.encEnd = true end
    else
      break
    end
  end
end

-- Membersihkan satu berkas. 'lalu(ok, pathHasil)' dipanggil saat selesai.
local function bersihkanFile(path, bising, deru, jelas, ratakan, kualitas, lalu, opsi)
  local kelas = muatKelasPengolah()
  if not kelas then
    bicara("Pengolah suara belum terunduh, tidak bisa merapikan. Periksa internet.")
    if lalu then lalu(false) end
    return
  end
  local C = { outBytes = 0, pts = 0 }
  C.lalu = lalu
  local ok, err = pcall(function()
    C.ex = MediaExtractor()
    C.ex.setDataSource(path)
    local mime, fmt, ti
    for i = 0, C.ex.getTrackCount() - 1 do
      local f = C.ex.getTrackFormat(i)
      local mm = tostring(f.getString(MediaFormat.KEY_MIME))
      if mm:find("audio") then ti = i; fmt = f; mime = mm; break end
    end
    if not ti then error("tidak ada jalur audio") end
    C.ex.selectTrack(ti)
    C.chIn = fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT) and bulat(fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)) or 1
    C.sr = fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE) and bulat(fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)) or 48000
    C.durasiUs = fmt.containsKey("durationUs") and fmt.getLong("durationUs") or 0
    C.dec = MediaCodec.createDecoderByType(mime)
    C.dec.configure(fmt, nil, nil, 0)
    C.dec.start()
    C.p = kelas.newInstance()
    C.pb = (opsi and opsi.lewat) and C.p.buatLewat(C.sr)
      or C.p.buatPembersih(C.sr, bising, deru or 1, jelas or 1, ratakan or 0)
    -- Penyaring neural (hanya saat merapikan, bukan transcode). Hanya 48 kHz; selain itu dilewati.
    if not (opsi and opsi.lewat) and opsi and (opsi.neural or 0) > 0 then
      local namaN = ({ "ringan", "sedang", "penuh" })[opsi.neural] or tostring(opsi.neural)
      if C.sr == 48000 then
        local okN = pcall(function() C.pb.aturNeural(opsi.neural) end)
        if okN then
          catatLog("Penyaring neural AKTIF saat merapikan, kekuatan " .. namaN .. ", 48 kHz")
        else
          catatLog("Penyaring neural gagal dinyalakan (pengolah mungkin belum nomor 16), dilewati")
        end
      else
        catatLog("Penyaring neural dilewati: rekaman " .. tostring(C.sr) .. " Hz, bukan 48 kHz")
      end
    end
    C.out = (opsi and opsi.out) or pathBersih(path)
    local br = BITRATE_RAPI[kualitas] or BITRATE_RAPI.sedang
    -- Hasil mengikuti format sumber: Opus tetap Opus (OGG), selain itu M4A.
    -- paksaM4A memaksa keluaran M4A (dipakai saat berbagi ke WhatsApp).
    local outOpus = not (opsi and opsi.paksaM4A) and mime:find("opus") ~= nil
    local okEnc = outOpus and pcall(function()
      local efmt = MediaFormat.createAudioFormat("audio/opus", C.sr, 1)
      efmt.setInteger(MediaFormat.KEY_BIT_RATE, br)
      efmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
      C.enc = MediaCodec.createEncoderByType("audio/opus")
      C.enc.configure(efmt, nil, nil, MediaCodec.CONFIGURE_FLAG_ENCODE)
      C.enc.start()
      C.mux = MediaMuxer(C.out, MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG)
    end)
    if not okEnc then
      -- M4A (AAC), juga cadangan kalau Opus gagal di HP ini
      pcall(function() if C.enc then C.enc.release() end end)
      C.enc = nil
      C.out = (opsi and opsi.out) or (tanpaEkstensi(path) .. " bersih.m4a")
      local efmt = MediaFormat.createAudioFormat("audio/mp4a-latm", C.sr, 1)
      efmt.setInteger(MediaFormat.KEY_BIT_RATE, br)
      efmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
      efmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
      C.enc = MediaCodec.createEncoderByType("audio/mp4a-latm")
      C.enc.configure(efmt, nil, nil, MediaCodec.CONFIGURE_FLAG_ENCODE)
      C.enc.start()
      C.mux = MediaMuxer(C.out, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    end
    C.track = -1
    C.info = MediaCodec.BufferInfo()
    C.dinfo = MediaCodec.BufferInfo()
    C.mono = byte[16384]
  end)
  if not ok then
    catatLog("Pembersih gagal disiapkan: " .. tostring(err))
    if C.ex then bersihkanTutup(C) end
    pcall(function() if C.out then hapus(C.out) end end)
    bicara("Rekaman ini tidak bisa dirapikan.")
    if lalu then lalu(false) end
    return
  end
  catatLog("Pembersih mulai: " .. File(path).getName() .. ", bising " .. bising .. ", " .. tostring(kualitas))
  C.tick = 0
  C.tickMaks = (C.durasiUs > 0 and math.floor(C.durasiUs / 1000000 * 25) or 0) + 8000
  local function putaran()
    C.tick = C.tick + 1
    if C.tick > C.tickMaks then
      catatLog("Pembersih dihentikan paksa (terlalu lama)")
      bersihkanTutup(C)
      pcall(function() hapus(C.out) end)
      bicara("Pembersihan terlalu lama, dibatalkan.")
      if lalu then lalu(false) end
      return
    end
    local okL, errL = pcall(bersihLangkah, C)
    if not okL then
      catatLog("Pembersih gagal: " .. tostring(errL))
      bersihkanTutup(C)
      pcall(function() hapus(C.out) end)
      bicara("Pembersihan gagal di tengah jalan.")
      if lalu then lalu(false) end
      return
    end
    if C.durasiUs > 0 then
      local persen = math.floor(100 * (C.pts / 2 / C.sr) / (C.durasiUs / 1000000))
      if persen >= (C.lapor or 0) + 45 and persen < 95 then
        C.lapor = persen
        bicara("Membersihkan, " .. persen .. " persen.")
      end
    end
    if C.encEnd then
      bersihkanTutup(C)
      pcall(function() MediaScannerConnection.scanFile(service, String{ C.out }, nil, nil) end)
      catatLog("Pembersih selesai: " .. File(C.out).getName() .. ", " .. C.outBytes .. " byte")
      if lalu then lalu(true, C.out) end
      return
    end
    REK.handler.postDelayed(Runnable{ run = putaran }, 8)
  end
  REK.handler.postDelayed(Runnable{ run = putaran }, 8)
end

-- Berbagi berkas. File Opus (.ogg) ditolak WhatsApp, jadi diubah dulu ke M4A (salin langsung, tanpa olah).
kirimBagikan = function(path)
  if not (path and File(path).exists()) then return end
  local e = ekstensi(path)
  if e == ".ogg" or e == ".opus" then
    bicara("Menyiapkan berkas untuk dibagikan, sebentar.")
    local tmp = tanpaEkstensi(path) .. " bagikan.m4a"
    bersihkanFile(path, 0, 0, 0, 0, "jernih", function(ok, out)
      local kirim = (ok and out and File(out).exists()) and out or path
      local okB = pcall(function() service.shareFile(kirim) end)
      if not okB then bicara("Maaf, berbagi gagal dibuka.") end
    end, { lewat = true, paksaM4A = true, out = tmp })
  else
    local okB = pcall(function() service.shareFile(path) end)
    if not okB then bicara("Maaf, berbagi gagal dibuka.") end
  end
end

-- Membersihkan dengan suara pemberitahuan + laporan ukuran.
local function mulaiBersih(path, bising, deru, jelas, ratakan, kualitas, lalu, umumkan, neural)
  local asalUk = File(path).length()
  bicara("Membersihkan, mohon tunggu sebentar.")
  nanti(500, function()
    bersihkanFile(path, bising, deru, jelas, ratakan, kualitas, function(ok, out)
      if ok and out then
        local t = "Selesai dirapikan, " .. File(out).getName()
        if umumkan then
          local uk = File(out).length()
          t = t .. ", ukuran " .. formatUkuran(uk)
          if asalUk > uk and asalUk > 0 then
            t = t .. ", dari " .. formatUkuran(asalUk)
          end
        end
        bicara(t .. ".")
        -- Tawaran berbagi hasil bersih (WhatsApp dan aplikasi lain)
        if umumkan then
          nanti(1200, function()
            pilih("Bagikan hasil bersih sekarang?", {
              "Ya, bagikan",
              "Tidak",
            }, function(j)
              if j == 1 then
                kirimBagikan(out)
              end
            end)
          end)
        end
      end
      if lalu then lalu(ok, out) end
    end, { neural = neural })
  end)
end

-- Mencari rekaman yang belum punya pasangan "bersih".
cariBelumRapi = function()
  local hasil = {}
  pcall(function()
    local arr = File(FOLDER_REKAMAN).listFiles()
    if not arr then return end
    for i = 0, arr.length - 1 do
      local f = arr[i]
      if f.isFile() and f.length() > 8192 then
        local nm = f.getName()
        local ext = nm:match("(%.[^.]+)$")
        ext = ext and ext:lower() or ""
        local base = nm:gsub("%.[^.]+$", "")
        local pp = f.getAbsolutePath()
        if EKS_AUDIO[ext] and not base:match(" bersih$")
            and not dilewati(pp) and not sudahBersih(pp) then
          hasil[#hasil + 1] = pp
        end
      end
    end
  end)
  return hasil
end

-- Merapikan daftar rekaman satu per satu.
rapikanSemua = function(daftar, s, i)
  i = i or 1
  if i > #daftar then
    bicara("Semua rekaman selesai dirapikan.")
    return
  end
  local path = daftar[i]
  local bising = TINGKAT[s.bising] or 2
  local deru = TINGKAT2[s.dengung] or 1
  local jelas = ({ mati = 0, sedang = 1, kuat = 2 })[s.rapiJelas] or 1
  local ratakan = s.rapiRatakan == "1" and 1 or 0
  local neural = ({ mati = 0, ringan = 1, sedang = 2, penuh = 3 })[s.neural] or 0
  bicara("Merapikan " .. i .. " dari " .. #daftar .. ".")
  nanti(1500, function()
    mulaiBersih(path, bising, deru, jelas, ratakan, s.rapiKualitas or "sedang", function()
      rapikanSemua(daftar, s, i + 1)
    end, false, neural)
  end)
end

-- Menawarkan merapikan satu rekaman (dipakai setelah rekam selesai).
-- Putar rekaman mentah dulu supaya pengguna bisa menilai kualitasnya,
-- ada tombol berhenti; setelah selesai atau berhenti, panggil 'lalu'.
local function dengarkanRekaman(path, lalu)
  local mp, selesai, dStop = nil, false, nil
  local function lanjut()
    if selesai then return end
    selesai = true
    pcall(function() if mp then mp.stop() end end)
    pcall(function() if mp then mp.release() end end)
    REK.mpTes = nil
    pcall(function() if dStop then dStop.hide() end end)
    nanti(400, lalu)
  end
  local ok = pcall(function()
    mp = MediaPlayer()
    mp.setDataSource(path)
    mp.prepare()
    mp.setOnCompletionListener(MediaPlayer.OnCompletionListener{ onCompletion = function(m) lanjut() end })
    REK.mpTes = mp
    mp.start()
  end)
  if not ok then bicara("Tidak bisa memutar rekaman ini."); lanjut(); return end
  local ids = {}
  dStop = LuaDialog(CTX)
  dStop.View = loadlayout({ LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
    { Button, id = "bStop", text = "Berhenti, lalu pilih rapikan", layout_width = "fill" } }, ids)
  dStop.setTitle("Memutar rekaman")
  ids.bStop.onClick = function() lanjut() end
  dStop.show()
end

-- Tawaran berbagi untuk file apa pun (dibersihkan atau tidak). Opus kini .ogg, main di WhatsApp.
tawarkanBagikan = function(path)
  if not (path and File(path).exists()) then return end
  nanti(1000, function()
    pilih("Bagikan rekaman ini?", { "Ya, bagikan", "Tidak" }, function(i)
      if i == 1 then kirimBagikan(path) end
    end)
  end)
end

tawarkanRapi = function(path, s, lalu)
  local bising = TINGKAT[s.bising] or 2
  local deru = TINGKAT2[s.dengung] or 1
  local jelas = ({ mati = 0, sedang = 1, kuat = 2 })[s.rapiJelas] or 1
  local ratakan = s.rapiRatakan == "1" and 1 or 0
  local kual = s.rapiKualitas or "sedang"
  local neural = ({ mati = 0, ringan = 1, sedang = 2, penuh = 3 })[s.neural] or 0
  if s.rapi == "otomatis" then
    mulaiBersih(path, bising, deru, jelas, ratakan, kual, lalu, true, neural)
    return
  end
  pilih("Rapikan rekaman ini sekarang?", {
    "Dengar dulu rekamannya",
    "Ya, rapikan sekarang",
    "Nanti saja, ingatkan lain kali",
    "Jangan untuk rekaman ini",
  }, function(i)
    if i == 1 then
      -- Putar dulu, lalu tawarkan lagi pilihan rapikan
      dengarkanRekaman(path, function() tawarkanRapi(path, s, lalu) end)
    elseif i == 2 then
      mulaiBersih(path, bising, deru, jelas, ratakan, kual, lalu, true, neural)
    elseif i == 4 then
      tandaiLewati(path)
      bicara("Baik, rekaman ini tidak ditawarkan lagi.")
      if lalu then lalu(false) end
      tawarkanBagikan(path) -- tetap tawarkan bagikan walau tidak dibersihkan
    else
      if lalu then lalu(false) end
      tawarkanBagikan(path) -- tetap tawarkan bagikan walau tidak dibersihkan
    end
  end)
end

-- =====================================================
-- COBA MIKROFON: rekam 5 detik dengan sumber terpilih lalu putar ulang
-- =====================================================
local function putarContoh(buf, bt)
  local cfg = AudioFormat.CHANNEL_OUT_MONO
  local minB = AudioTrack.getMinBufferSize(SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT)
  local trk
  local ok = pcall(function()
    trk = AudioTrack(AudioManager.STREAM_MUSIC, SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT,
      math.max(minB * 2, SAMPLE_RATE), AudioTrack.MODE_STREAM)
    trk.play()
  end)
  local function matikanSco()
    if bt then pcall(function()
      local am = service.getSystemService(Context.AUDIO_SERVICE)
      am.setBluetoothScoOn(false); am.stopBluetoothSco()
    end) end
  end
  if not ok or not trk then matikanSco(); bicara("Tidak bisa memutar contoh."); return end
  local i, off = 1, 0
  local function tik()
    if not buf[i] then
      pcall(function() trk.stop() end); pcall(function() trk.release() end)
      matikanSco()
      bicara("Selesai mencoba mikrofon.")
      return
    end
    local item = buf[i]
    local sisa = item.n - off
    local ditulis = 0
    pcall(function() ditulis = bulat(trk.write(item.d, off, sisa, AudioTrack.WRITE_NON_BLOCKING)) end)
    if ditulis > 0 then off = off + ditulis end
    if off >= item.n then i = i + 1; off = 0 end
    REK.handler.postDelayed(Runnable{ run = tik }, 8)
  end
  tik()
end

cobaMikrofon = function(s)
  if REK.aktif then bicara("Tidak bisa mencoba saat sedang merekam."); return end
  if not REK.handler then REK.handler = Handler(Looper.getMainLooper()) end
  local bt = false
  local sumber = MediaRecorder.AudioSource.MIC
  if s.mikSumber == "bluetooth" then
    sumber = MediaRecorder.AudioSource.VOICE_COMMUNICATION
    pcall(function()
      local am = service.getSystemService(Context.AUDIO_SERVICE)
      am.startBluetoothSco(); am.setBluetoothScoOn(true)
    end)
    bt = true
  end
  local cfg = AudioFormat.CHANNEL_IN_MONO
  local minB = AudioRecord.getMinBufferSize(SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT)
  if minB <= 0 then bicara("Mikrofon tidak didukung HP ini."); return end
  local rec
  local ok = pcall(function()
    rec = AudioRecord(sumber, SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT, math.max(minB * 4, SAMPLE_RATE * 2))
  end)
  if not ok or not rec or rec.getState() ~= AudioRecord.STATE_INITIALIZED then
    if bt then pcall(function() service.getSystemService(Context.AUDIO_SERVICE).stopBluetoothSco() end) end
    bicara("Mikrofon tidak bisa dibuka. Mungkin izin belum diberikan.")
    return
  end
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    local luar, dalam, btd
    for _, d in ipairs(luajava.astable(am.getDevices(AudioManager.GET_DEVICES_INPUTS))) do
      local t = bulat(d.getType())
      if t == 3 or t == 11 or t == 12 or t == 22 then luar = luar or d
      elseif t == 15 then dalam = dalam or d
      elseif t == 7 then btd = btd or d end
    end
    local p
    if s.mikSumber == "hp" then p = dalam
    elseif s.mikSumber == "eksternal" then p = luar or dalam
    elseif s.mikSumber == "bluetooth" then p = btd
    else p = luar or dalam end
    if p then rec.setPreferredDevice(p) end
  end)
  local maxBytes = SAMPLE_RATE * 2 * 5
  local buf, terkumpul = {}, 0
  local tmp = byte[CHUNK]
  bicara("Merekam contoh lima detik. Silakan bicara.")
  nanti(bt and 1300 or 500, function()
    local okS = pcall(function() rec.startRecording() end)
    if not okS then
      pcall(function() rec.release() end)
      if bt then pcall(function() service.getSystemService(Context.AUDIO_SERVICE).stopBluetoothSco() end) end
      bicara("Mikrofon menolak merekam.")
      return
    end
    pcall(function()
      local d = rec.getRoutedDevice(); local label = "mik HP"
      if d then local t = bulat(d.getType())
        if t == 3 or t == 4 or t == 11 or t == 12 or t == 22 then label = "mik eksternal"
        elseif t == 7 then label = "mik Bluetooth" end end
      catatLog("Coba mikrofon pakai " .. label)
    end)
    local function rekamTik()
      if terkumpul < maxBytes then
        local n = 0
        pcall(function() n = bulat(rec.read(tmp, 0, CHUNK)) end)
        if n and n > 0 then
          local potong = byte[n]
          System.arraycopy(tmp, 0, potong, 0, n)
          buf[#buf + 1] = { d = potong, n = n }
          terkumpul = terkumpul + n
        end
        REK.handler.postDelayed(Runnable{ run = rekamTik }, 10)
      else
        pcall(function() rec.stop() end); pcall(function() rec.release() end)
        bicara("Memutar ulang hasilnya.")
        nanti(700, function() putarContoh(buf, bt) end)
      end
    end
    rekamTik()
  end)
end

-- =====================================================
-- TAMPILAN
-- =====================================================
pilih = function(judul, daftar, saatDipilih)
  local ids = {}
  local d = LuaDialog(CTX)
  d.View = loadlayout({ GridView, id = "daftar", numColumns = 1, layout_width = "fill", layout_height = "fill" }, ids)
  ids.daftar.adapter = SingleLineAdapter(service, String(daftar))
  d.setTitle(judul)
  d.setButton3("Batal")
  ids.daftar.onItemClick = function(l, v, i)
    d.hide()
    local ok, err = pcall(saatDipilih, bulat(i) + 1)
    if not ok then gagal("Terjadi kesalahan", err) end
  end
  d.show()
end

local function tentang()
  local ids = {}
  local d = LuaDialog(CTX)
  local nomor = (bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")
  local infoPustaka = nomor and ("Pengolah suara terpasang, nomor " .. nomor .. ".") or "Pengolah suara belum terunduh."
  d.View = loadlayout({ LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
    { TextView, layout_width = "fill", text =
      "Perekam Suara Jieshuo versi " .. VERSI .. "\n" ..
      "Buatan Bang Joni\n\n" ..
      infoPustaka .. "\n\n" ..
      "Kritik dan saran:\n" ..
      "marjoni.rizki@gmail.com\n\n" ..
      "Rekaman disimpan di folder jieshuo, Rekaman.\n" ..
      "Pengaturan dan file log ada di folder jieshuo, PerekamBangJoni." },
    { Button, id = "bTutup", text = "Tutup", layout_width = "fill" },
  }, ids)
  d.setTitle("Tentang plugin")
  ids.bTutup.onClick = function() d.hide() end
  d.show()
end

-- =====================================================
-- PEMERIKSAAN HP, LAPORAN, DAN PEMBARUAN
-- =====================================================
local function tampilTeks(judul, teks)
  local ids = {}
  local d = LuaDialog(CTX)
  d.View = loadlayout({ ScrollView, layout_width = "fill", layout_height = "fill",
    { LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
      { TextView, layout_width = "fill", text = teks },
      { Button, id = "bTutup", text = "Tutup", layout_width = "fill", allCaps = false },
    } }, ids)
  d.setTitle(judul)
  ids.bTutup.onClick = function() d.hide() end
  d.show()
end

local function ujiStereo(sumber)
  local cfg = AudioFormat.CHANNEL_IN_STEREO
  local minB = AudioRecord.getMinBufferSize(SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT)
  if minB <= 0 then return "stereo tidak didukung" end
  local besar = SAMPLE_RATE * 4
  local rec = AudioRecord(sumber, SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT, math.max(minB * 2, besar * 2))
  if rec.getState() ~= AudioRecord.STATE_INITIALIZED then
    pcall(function() rec.release() end)
    return "tidak bisa dibuka"
  end
  local buf = byte[besar]
  rec.startRecording()
  local total = 0
  local t0 = System.currentTimeMillis()
  while total < besar and System.currentTimeMillis() - t0 < 3000 do
    local n = bulat(rec.read(buf, total, besar - total))
    if n <= 0 then break end
    total = total + n
  end
  pcall(function() rec.stop() end)
  pcall(function() rec.release() end)
  if total < 4000 then return "tidak ada data suara" end
  local bb = ByteBuffer.wrap(buf).order(ByteOrder.LITTLE_ENDIAN)
  local sama, jum, l2, r2 = 0, 0, 0, 0
  for i = 0, total - 4, 64 do
    local a = bb.getShort(i)
    local b = bb.getShort(i + 2)
    if a == b then sama = sama + 1 end
    jum = jum + 1
    l2 = l2 + a * a
    r2 = r2 + b * b
  end
  if l2 + r2 < 10 * jum then return "sunyi total, mikrofon mungkin diblokir" end
  local kembar = sama * 100 / jum
  local selisih = 10 * math.log((l2 + 1) / (r2 + 1), 10)
  local tingkat = 10 * math.log((l2 + r2) / (2 * jum) / 1073741824 + 1e-12, 10)
  return string.format("kiri dan kanan sama persis %.0f%%, selisih %.1f dB, tingkat suara ruangan %.0f dB, artinya %s",
    kembar, selisih, tingkat, kembar > 90 and "stereo palsu (satu mikrofon)" or "dua mikrofon nyata")
end

local FORMAT_HP = { { "audio/mp4a-latm", "M4A (AAC)" }, { "audio/opus", "Opus" },
  { "audio/flac", "FLAC" }, { "audio/amr-wb", "AMR-WB" } }
local function cekFormatHP()
  local L = { "WAV: selalu bisa, tanpa kompres" }
  for _, m in ipairs(FORMAT_HP) do
    local ok = pcall(function()
      local c = MediaCodec.createEncoderByType(m[1])
      c.release()
    end)
    L[#L + 1] = m[2] .. ": " .. (ok and "didukung" or "tidak didukung")
  end
  return L
end

local function cekKemampuan()
  local L = {}
  local function t(x) L[#L + 1] = tostring(x) end
  t("Perekam Suara Jieshuo versi " .. VERSI)
  pcall(function()
    t("HP: " .. tostring(Build.MANUFACTURER) .. " " .. tostring(Build.MODEL) .. ", Android " ..
      tostring(Build.VERSION.RELEASE) .. ", SDK " .. tostring(Build.VERSION.SDK_INT))
  end)
  pcall(function()
    local pi = service.getPackageManager().getPackageInfo(service.getPackageName(), 0)
    t("Jieshuo: " .. tostring(service.getPackageName()) .. " versi " .. tostring(pi.versionName))
  end)
  local nomor = (bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")
  t("Pengolah suara: " .. (nomor and ("nomor " .. nomor) or "belum terunduh"))
  pcall(function() t("Sisa memori: " .. formatUkuran(File(AKAR).getUsableSpace())) end)
  pcall(function()
    local bm = service.getSystemService(Context.BATTERY_SERVICE)
    t("Baterai: " .. tostring(bm.getIntProperty(4)) .. "%")
  end)
  pcall(function()
    local pm = service.getSystemService(Context.POWER_SERVICE)
    t("Mode hemat baterai: " .. (pm.isPowerSaveMode() and "MENYALA, bisa mengganggu rekaman saat layar mati" or "mati"))
    t("Jieshuo dikecualikan dari pengoptimalan baterai: " ..
      (pm.isIgnoringBatteryOptimizations(service.getPackageName()) and "ya" or "TIDAK, rekaman panjang bisa terhenti"))
  end)
  pcall(function()
    local izin = service.checkSelfPermission("android.permission.RECORD_AUDIO")
    t("Izin mikrofon untuk Jieshuo: " .. (izin == 0 and "diberikan" or "TIDAK diberikan"))
  end)
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    local mentah = tostring(am.getProperty("android.media.property.SUPPORT_AUDIO_SOURCE_UNPROCESSED"))
    t("Mikrofon mentah (tanpa olahan HP): " .. (mentah == "true" and "didukung" or "tidak didukung"))
    t("Laju sampel bawaan HP: " .. tostring(am.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)) .. " Hz")
    local j = jenisEarphone(am)
    t("Earphone tersambung sekarang: " .. (j or "tidak ada"))
  end)
  pcall(function()
    local pm = service.getSystemService(Context.POWER_SERVICE)
    local nama = { [0] = "normal", "hangat ringan", "hangat", "panas", "sangat panas", "darurat", "mati" }
    local suhu = bulat(pm.getCurrentThermalStatus())
    t("Suhu HP: " .. tostring(nama[suhu] or suhu))
  end)
  for _, e in ipairs({ { NoiseSuppressor, "Penghilang bising bawaan" },
    { AutomaticGainControl, "Penguat suara bawaan" }, { AcousticEchoCanceler, "Peredam gema bawaan" } }) do
    local ok, ada = pcall(function() return e[1].isAvailable() end)
    t(e[2] .. ": " .. ((ok and ada) and "tersedia" or "tidak tersedia"))
  end
  for _, baris in ipairs(cekFormatHP()) do t("Format " .. baris) end
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    local nama = { [15] = "bawaan", [3] = "kabel", [11] = "USB", [22] = "USB headset", [7] = "Bluetooth", [26] = "Bluetooth LE" }
    local daftar = {}
    for _, d in ipairs(luajava.astable(am.getDevices(AudioManager.GET_DEVICES_INPUTS))) do
      local tp = bulat(d.getType())
      if nama[tp] then
        local alamat = tostring(d.getAddress() or "")
        table.insert(daftar, nama[tp] .. (alamat ~= "" and (" (" .. alamat .. ")") or ""))
      end
    end
    t("Mikrofon terdeteksi: " .. (#daftar > 0 and table.concat(daftar, ", ") or "tidak ada"))
  end)
  local ok1, h1 = pcall(ujiStereo, MediaRecorder.AudioSource.MIC)
  t("Uji stereo mikrofon bawah: " .. tostring(h1))
  local ok2, h2 = pcall(ujiStereo, MediaRecorder.AudioSource.CAMCORDER)
  t("Uji stereo mikrofon atas: " .. tostring(h2))
  -- Kemampuan audio latensi rendah dan mode telepon Bluetooth
  pcall(function()
    local pm = service.getPackageManager()
    t("Audio latensi rendah: " .. (pm.hasSystemFeature("android.hardware.audio.low_latency") and "tersedia, bisa untuk dengar langsung kabel jeda pendek" or "tidak tersedia"))
    t("Audio pro: " .. (pm.hasSystemFeature("android.hardware.audio.pro") and "tersedia" or "tidak tersedia"))
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    pcall(function()
      local fpb = am.getProperty(AudioManager.PROPERTY_OUTPUT_FRAMES_PER_BUFFER)
      if fpb then t("Penyangga keluaran bawaan: " .. tostring(fpb) .. " sampel") end
    end)
    t("Mode telepon Bluetooth untuk mik BT: " .. (am.isBluetoothScoAvailableOffCall() and "tersedia" or "tidak tersedia"))
  end)
  -- Seri dan kemampuan Bluetooth HP (versi ditebak dari fitur; Android tak memberi nomor persis)
  pcall(function()
    local bm = service.getSystemService("bluetooth")
    local ad = bm and bm.getAdapter()
    if not ad then t("Bluetooth HP: tidak ada atau sedang mati"); return end
    local fitur = {}
    local function cek(nama, fn)
      local ok, v = pcall(fn)
      if ok and v then fitur[#fitur + 1] = nama; return true end
      return false
    end
    local phy2 = cek("2M PHY, kecepatan ganda", function() return ad.isLe2MPhySupported() end)
    local coded = cek("jangkauan jauh (Coded PHY)", function() return ad.isLeCodedPhySupported() end)
    local extAdv = cek("iklan diperluas", function() return ad.isLeExtendedAdvertisingSupported() end)
    local perAdv = cek("iklan berkala", function() return ad.isLePeriodicAdvertisingSupported() end)
    local leAudio = false
    pcall(function()
      local SC = luajava.bindClass("android.bluetooth.BluetoothStatusCodes")
      if bulat(ad.isLeAudioSupported()) == bulat(SC.FEATURE_SUPPORTED) then leAudio = true; fitur[#fitur + 1] = "LE Audio" end
    end)
    pcall(function()
      local SC = luajava.bindClass("android.bluetooth.BluetoothStatusCodes")
      if bulat(ad.isLeAudioBroadcastSourceSupported()) == bulat(SC.FEATURE_SUPPORTED) then fitur[#fitur + 1] = "siaran LE Audio (Auracast)" end
    end)
    local seri
    if leAudio then seri = "setara Bluetooth 5.2 ke atas, ada LE Audio"
    elseif phy2 or extAdv or perAdv or coded then seri = "setara Bluetooth 5.0 ke atas"
    else seri = "setara Bluetooth 4.x" end
    t("Bluetooth HP: " .. seri)
    t("Fitur Bluetooth HP: " .. (#fitur > 0 and table.concat(fitur, ", ") or "dasar"))
  end)
  -- Codec dan baterai perangkat Bluetooth (sering terkunci izin; kalau tak terbaca dilewati)
  pcall(function()
    local bm = service.getSystemService("bluetooth")
    local ad = bm and bm.getAdapter()
    if not ad then return end
    local devs = luajava.astable(ad.getBondedDevices().toArray())
    for _, d in ipairs(devs) do
      pcall(function()
        local bat = bulat(d.getBatteryLevel())
        if bat >= 0 then t("Baterai perangkat Bluetooth " .. tostring(d.getName()) .. ": " .. bat .. "%") end
      end)
    end
  end)
  -- Sumber mikrofon yang bisa dibuka di HP ini
  pcall(function()
    local cfg = AudioFormat.CHANNEL_IN_MONO
    local minB = AudioRecord.getMinBufferSize(SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT)
    local besar = math.max(minB, 4096)
    local src = {
      { MediaRecorder.AudioSource.MIC, "mik biasa" },
      { MediaRecorder.AudioSource.CAMCORDER, "kamera" },
      { MediaRecorder.AudioSource.VOICE_RECOGNITION, "pengenalan suara" },
      { MediaRecorder.AudioSource.VOICE_COMMUNICATION, "komunikasi" },
      { MediaRecorder.AudioSource.UNPROCESSED, "mentah" },
    }
    local ada = {}
    for _, s in ipairs(src) do
      local ok = pcall(function()
        local ar = AudioRecord(s[1], SAMPLE_RATE, cfg, AudioFormat.ENCODING_PCM_16BIT, besar)
        local st = ar.getState()
        ar.release()
        if st ~= AudioRecord.STATE_INITIALIZED then error("gagal") end
      end)
      if ok then ada[#ada + 1] = s[2] end
    end
    t("Sumber mikrofon didukung: " .. (#ada > 0 and table.concat(ada, ", ") or "tidak ada"))
  end)
  -- Efek audio yang tersedia di HP
  pcall(function()
    local AE = luajava.bindClass("android.media.audiofx.AudioEffect")
    local ds = luajava.astable(AE.queryEffects())
    local a = {}
    for _, d in ipairs(ds) do
      local nm = tostring(d.name or "")
      if nm ~= "" then a[#a + 1] = nm end
    end
    t("Efek audio tersedia: " .. (#a > 0 and table.concat(a, ", ") or "tidak ada"))
  end)
  -- Alat tersambung (headset Bluetooth, headset kabel, mik eksternal) dan kemampuannya
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    local namaTipe = { [3] = "Headset kabel", [4] = "Headphone kabel", [22] = "Headset USB", [11] = "Alat USB",
      [7] = "Headset Bluetooth, mode telepon", [8] = "Bluetooth musik", [26] = "Bluetooth LE", [27] = "Bluetooth LE siaran" }
    local minat = { [3] = true, [4] = true, [22] = true, [11] = true, [7] = true, [8] = true, [26] = true, [27] = true }
    local terlihat, urut = {}, {}
    for _, d in ipairs(luajava.astable(am.getDevices(3))) do -- GET_DEVICES_ALL
      local tp = bulat(d.getType())
      if minat[tp] then
        local alamat = ""
        pcall(function() alamat = tostring(d.getAddress() or "") end)
        local k = tp .. "/" .. alamat
        if not terlihat[k] then
          terlihat[k] = { tp = tp, src = false, sink = false, nama = "", sr = "", chn = "" }
          urut[#urut + 1] = k
          pcall(function() terlihat[k].nama = tostring(d.getProductName() or "") end)
          pcall(function()
            local a = {}
            for _, r in ipairs(luajava.astable(d.getSampleRates())) do a[#a + 1] = tostring(bulat(r)) end
            if #a > 0 then terlihat[k].sr = table.concat(a, "/") end
          end)
          pcall(function()
            local a = {}
            for _, c in ipairs(luajava.astable(d.getChannelCounts())) do a[#a + 1] = tostring(bulat(c)) end
            if #a > 0 then terlihat[k].chn = table.concat(a, "/") end
          end)
        end
        pcall(function() if d.isSource() then terlihat[k].src = true end end)
        pcall(function() if d.isSink() then terlihat[k].sink = true end end)
      end
    end
    if #urut == 0 then
      t("Alat tersambung, headset atau mik luar: tidak ada")
    else
      for _, k in ipairs(urut) do
        local e = terlihat[k]
        local guna = {}
        if e.src then guna[#guna + 1] = "bisa jadi mik" end
        if e.sink then guna[#guna + 1] = "bisa untuk dengar langsung" end
        local rinci = ""
        if e.sr ~= "" then rinci = rinci .. ", laju sampel " .. e.sr .. " Hz" end
        if e.chn ~= "" then rinci = rinci .. ", saluran " .. e.chn end
        t("Alat tersambung: " .. (namaTipe[e.tp] or ("tipe " .. e.tp)) ..
          (e.nama ~= "" and (" (" .. e.nama .. ")") or "") ..
          ", " .. (#guna > 0 and table.concat(guna, " dan ") or "tersambung") .. rinci)
      end
    end
  end)
  pcall(function()
    local nilai, label = daftarMesin()
    local nama = {}
    for i = 2, #label do nama[#nama + 1] = label[i] .. " (" .. nilai[i] .. ")" end
    t("Mesin TTS terpasang: " .. (#nama > 0 and table.concat(nama, ", ") or "tidak ada"))
    local st = setelanSuara()
    if st.ttsMesin ~= "jieshuo" then
      local nv = daftarSuara(st.ttsMesin)
      t("Suara bahasa Indonesia di mesin terpilih: " .. (nv and tostring(#nv - 1) or "mesin belum siap"))
    end
  end)
  -- Uji kecepatan pengolah dengan semua fitur menyala
  local okK, hK = pcall(function()
    local uji = salin(AWAL)
    uji.bising, uji.dengung, uji.desis, uji.kunci, uji.duamik = "kuat", "kuat", "kuat", "sedang", "1"
    uji.bass, uji.treble, uji.ratakan, uji.penguat = "2", "2", "1", "3"
    local p = buatPengolah(uji, 2, true)
    if not p then return "pengolah belum terunduh" end
    local b = byte[4096]
    local bb = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN)
    local acak = 12345
    for i = 0, 4094, 2 do
      acak = (acak * 1103515245 + 12345) % 2147483648
      bb.putShort(i, (acak % 6000) - 3000)
    end
    local m = byte[16384]
    local t0 = System.currentTimeMillis()
    for _ = 1, 469 do
      p.proses(b, 4096)
      p.ambilMonitor(m, 16384)
    end
    local ms = System.currentTimeMillis() - t0
    return string.format("%d milidetik untuk 10 detik suara stereo dengan semua fitur, sekitar %.0f%% tenaga", ms, ms / 100)
  end)
  t("Uji kecepatan pengolah: " .. tostring(hK))
  return L
end

-- Laporan status fitur: untuk tiap kemampuan, apakah DIPAKAI, tersedia tapi belum
-- dipakai, atau tidak didukung HP. Supaya ketahuan sampai di mana ekstensi ini
-- memanfaatkan HP, dan bagian mana yang masih bisa ditingkatkan.
local function laporanStatusFitur(s)
  local L = {}
  local function t(x) L[#L + 1] = x end
  local nDipakai, nBelum, nTidak = 0, 0, 0
  local function tandai(dipakai, tersedia)
    if not tersedia then nTidak = nTidak + 1; return "tidak didukung HP"
    elseif dipakai then nDipakai = nDipakai + 1; return "DIPAKAI"
    else nBelum = nBelum + 1; return "tersedia, belum dipakai" end
  end
  local function efekAda(cls)
    local ok, v = pcall(function() return cls.isAvailable() end)
    return ok and v
  end
  -- Nama efek yang ada di HP (untuk cek efek pemantauan)
  local efekNama = {}
  pcall(function()
    local AE = luajava.bindClass("android.media.audiofx.AudioEffect")
    for _, d in ipairs(luajava.astable(AE.queryEffects())) do
      efekNama[tostring(d.name or ""):lower()] = true
    end
  end)
  local function efekPunya(kata)
    for nm in pairs(efekNama) do if nm:find(kata, 1, true) then return true end end
    return false
  end

  t("== TANGKAPAN SUARA (saat merekam) ==")
  t("Penghilang bising bawaan HP: " .. tandai(s.ns == "1", efekAda(NoiseSuppressor)))
  t("Peredam gema bawaan HP: " .. tandai(s.aec == "1", efekAda(AcousticEchoCanceler)))
  t("Penguat suara bawaan HP (AGC): " .. tandai(s.agc == "1", efekAda(AutomaticGainControl)))
  local adaV2 = false
  pcall(function()
    local AE = luajava.bindClass("android.media.audiofx.AudioEffect")
    for _, d in ipairs(luajava.astable(AE.queryEffects())) do
      if tostring(d.name or ""):lower():find("gain control v2") then adaV2 = true break end
    end
  end)
  t("Perata volume otomatis (AGC V2): " .. tandai(s.agc2 == "1", adaV2))

  t("== PENGOLAHAN SUARA (perangkat lunak, selalu bisa) ==")
  local olah = s.olah == "1"
  t("Penghilang bising cerdas: " .. tandai(olah and s.bising ~= "mati", true))
  t("Penyaring dengung dan angin: " .. tandai(olah and s.dengung ~= "mati", true))
  t("Penjernih suara: " .. tandai(olah and s.jelas ~= "mati", true))
  t("Pengurang desis: " .. tandai(olah and s.desis ~= "mati", true))
  t("Pengatur bass: " .. tandai(olah and s.bass ~= "0", true))
  t("Pengatur treble: " .. tandai(olah and s.treble ~= "0", true))
  t("Pengunci suara dekat: " .. tandai(olah and s.kunci ~= "mati", true))
  t("Jarak suara masuk: " .. tandai(olah and s.jarakMasuk ~= "longgar", true))
  t("Utamakan suara manusia: " .. tandai(olah and s.suaraOrang == "1", true))
  t("Penyama volume (leveler): " .. tandai(olah and s.ratakan == "1", true))
  t("Penguat digital: " .. tandai(olah and s.penguat ~= "0", true))
  -- Penyaring neural (butuh pengolah nomor 16 ke atas)
  local nomorDex = 0
  pcall(function()
    nomorDex = tonumber(((bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")) or "") or 0
  end)
  if nomorDex < 16 then
    nBelum = nBelum + 1
    t("Penyaring neural (saat merapikan): pengolah masih nomor " .. nomorDex .. ", butuh nomor 16")
  else
    t("Penyaring neural (saat merapikan): " .. tandai(s.neural and s.neural ~= "mati", true))
  end
  if nomorDex < 17 then
    nBelum = nBelum + 1
    t("Penyaring neural (saat merekam): pengolah masih nomor " .. nomorDex .. ", butuh nomor 17")
  else
    t("Penyaring neural (saat merekam): " .. tandai(s.neuralRekam and s.neuralRekam ~= "mati", true))
  end
  if nomorDex < 18 then
    nBelum = nBelum + 1
    t("Mode air atau kerumunan: pengolah masih nomor " .. nomorDex .. ", butuh nomor 18")
  else
    t("Mode air atau kerumunan: " .. tandai(s.air and s.air ~= "mati", true))
  end

  t("== EFEK SUARA CANTIK ==")
  do
    t("Preset efek: " .. tostring(s.presetCantik or "sendiri"))
    local adaEfek = false
    for _, ef in ipairs({ { "eqVok", "Equalizer vokal" }, { "kompVok", "Kompresor vokal" }, { "hangat", "Kehangatan" },
      { "chorus", "Chorus" },
      { "gJumlah", "Gaung jumlah" }, { "gJeda", "Gaung jeda awal" }, { "gPanjang", "Gaung panjang ekor" },
      { "gUkuran", "Gaung ukuran ruang" }, { "gGelap", "Gaung kehangatan" }, { "gRendah", "Gaung potong rendah" },
      { "gRapat", "Gaung kerapatan" }, { "gMod", "Gaung modulasi" }, { "gLebar", "Gaung lebar stereo" },
      { "eJumlah", "Gema jumlah" }, { "eJarak", "Gema jarak" }, { "ePantul", "Gema banyak pantul" },
      { "eCerah", "Gema kecerahan" }, { "ePingpong", "Gema pingpong" },
      { "lebar", "Pelebar stereo" } }) do
      local v = s[ef[1]] or "0"
      if (tonumber(v) or 0) > 0 then adaEfek = true; t(ef[2] .. ": " .. v .. " persen") end
    end
    if not adaEfek then t("Semua efek cantik: mati") end
  end

  t("== NARASI TUTORIAL ==")
  t("Narasi TTS bersih otomatis (baca layar): " .. tandai(s.narasi == "hidup", true))
  if s.narasi == "hidup" then
    t("Narasikan juga menu Jieshuo: " .. (s.narasiMenu == "1" and "ya" or "tidak"))
  end

  t("== PEMANTAUAN (dengar langsung) ==")
  t("Dengar langsung: " .. tandai(s.dengar ~= "mati", true))
  local lowlat = false
  pcall(function() lowlat = service.getPackageManager().hasSystemFeature("android.hardware.audio.low_latency") end)
  t("Jeda pendek, latensi rendah (hanya kabel atau USB): " .. tandai(s.latensiRendah == "1", lowlat))
  t("Penguat kekerasan pemantauan (Loudness Enhancer): " ..
    (efekPunya("loudness") and "tersedia untuk pemantauan, belum dipakai" or "tidak ada"))
  t("Perata dinamis pemantauan (DynamicsProcessing): " ..
    (efekPunya("dynamicsprocessing") and "tersedia untuk pemantauan, belum dipakai" or "tidak ada"))

  t("== FORMAT SIMPAN ==")
  t("Format dipakai sekarang: " .. tostring(s.format))
  t("Bisa dipilih: M4A, Opus, WAV")
  t("Encoder ada tapi belum dipakai: FLAC dan AMR-WB (Android tak punya wadah FLAC yang mudah)")

  t("== BLUETOOTH ==")
  t("Seri dan baterai Bluetooth: lihat di Periksa kemampuan HP")
  t("Codec Bluetooth aktif (SBC, AAC, aptX, LDAC): terkunci Android, tidak bisa dibaca dari plugin")

  t("== RINGKASAN ==")
  t("Dipakai: " .. nDipakai .. " fitur. Tersedia tapi belum dipakai: " .. nBelum ..
    ". Tidak didukung HP: " .. nTidak .. ".")
  return L
end

local function buatLaporan()
  local L = { "LAPORAN PEREKAM SUARA JIESHUO", "Dibuat: " .. waktuSekarang("dd-MM-yyyy HH:mm:ss"), "",
    "KEMAMPUAN HP:" }
  local model = "HP"
  pcall(function() model = tostring(Build.MANUFACTURER) .. " " .. tostring(Build.MODEL) end)
  for _, x in ipairs(cekKemampuan()) do L[#L + 1] = "- " .. x end
  L[#L + 1] = ""
  L[#L + 1] = "PENGATURAN:"
  local s = muatSetelan()
  local baris = {}
  for _, k in ipairs(URUTAN) do baris[#baris + 1] = k .. "=" .. tostring(s[k]) end
  L[#L + 1] = table.concat(baris, ", ")
  L[#L + 1] = ""
  L[#L + 1] = "CATATAN TERBARU:"
  local log = {}
  for b in (bacaTeks(FILE_LOG) or ""):gmatch("[^\n]+") do log[#log + 1] = b end
  local awal = math.max(1, #log - 400)
  for i = awal, #log do L[#L + 1] = log[i] end
  local teks = table.concat(L, "\n")
  teks = teks:gsub("/Rekaman/[^\n]*", "/Rekaman/(nama file disembunyikan)")
  if #teks > 90000 then teks = teks:sub(1, 2000) .. "\n...\n" .. teks:sub(-88000) end
  pcall(tulisTeks, FILE_LAPORAN, teks .. "\n", false)
  return teks, model
end

local function kirimEmail(subjek, isi)
  local Intent = luajava.bindClass("android.content.Intent")
  local Uri = luajava.bindClass("android.net.Uri")
  local it = Intent(Intent.ACTION_SENDTO)
  it.setData(Uri.parse("mailto:" .. EMAIL_PEMBUAT))
  it.putExtra(Intent.EXTRA_SUBJECT, subjek)
  it.putExtra(Intent.EXTRA_TEXT, isi)
  it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
  service.startActivity(it)
end

local function versiLebihBaru(a, b)
  local pa, pb = {}, {}
  for x in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(x) end
  for x in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(x) end
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then return x > y end
  end
  return false
end

local function lokasiPlugin()
  local src = tostring(debug.getinfo(1, "S").source or "")
  if src:sub(1, 1) == "@" then src = src:sub(2) end
  return src
end

local function pasangPembaruan(versiBaru)
  local tmp = FOLDER_DATA .. "/main_baru.lua"
  unduhKe(URL_PLUGIN, tmp, 15000)
  local isi = bacaTeks(tmp)
  if not isi or not isi:find("Perekam Suara Jieshuo", 1, true) then error("File pembaruan tidak sah") end
  local fn, errLoad = load(isi, "=pembaruan")
  if not fn then error("File pembaruan rusak: " .. tostring(errLoad)) end
  local tujuan = lokasiPlugin()
  if tujuan == "" or not File(tujuan).exists() then error("Lokasi plugin tidak ditemukan: " .. tujuan) end
  salinFile(File(tujuan), File(FOLDER_DATA .. "/main_cadangan.lua"))
  tulisTeks(tujuan, isi .. "\n", false)
  hapus(tmp)
  catatLog("Plugin diperbarui dari versi " .. VERSI .. " ke " .. versiBaru .. ". Cadangan versi lama: main_cadangan.lua")
end

local function cekPembaruanPlugin(paksa)
  local sekarang = System.currentTimeMillis()
  local terakhir = tonumber(((bacaTeks(FILE_CEK_PLUGIN) or ""):match("%d+")) or "") or 0
  if not paksa and sekarang - terakhir < 86400000 then return end
  local tmp = FOLDER_DATA .. "/versi_plugin.tmp"
  local ok, err = pcall(unduhKe, URL_VERSI_PLUGIN, tmp, 6000)
  if not ok then
    catatLog("Cek pembaruan plugin gagal: " .. tostring(err))
    if paksa then bicara("Pemeriksaan gagal. Periksa internet.") end
    return
  end
  pcall(tulisTeks, FILE_CEK_PLUGIN, tostring(sekarang), false)
  local jauh = (bacaTeks(tmp) or ""):match("%d+[%.%d]*")
  hapus(tmp)
  if jauh and versiLebihBaru(jauh, VERSI) then
    catatLog("Versi plugin baru tersedia: " .. jauh)
    pilih("Versi baru " .. jauh .. " tersedia. Perbarui sekarang?", { "Ya, perbarui sekarang", "Nanti saja" }, function(i)
      if i ~= 1 then return end
      if REK.aktif then
        bicara("Tidak bisa memperbarui saat merekam.")
        return
      end
      bicara("Mengunduh pembaruan.")
      nanti(800, function()
        local ok2, err2 = pcall(pasangPembaruan, jauh)
        if ok2 then
          bicara("Plugin diperbarui ke versi " .. jauh .. ". Jalankan plugin lagi untuk memakai versi baru.")
        else
          gagal("Pembaruan plugin gagal", err2)
        end
      end)
    end)
  elseif paksa then
    bicara("Plugin sudah versi terbaru, " .. VERSI .. ".")
  end
end

-- =====================================================
-- PANDUAN PENGGUNAAN
-- =====================================================
local function unduhPanduan()
  local tmp = FOLDER_DATA .. "/panduan.tmp"
  unduhKe(URL_PANDUAN, tmp, 10000)
  local isi = bacaTeks(tmp)
  if not isi or not isi:find("## ", 1, true) then
    hapus(tmp)
    error("isi panduan tidak sah")
  end
  hapus(FILE_PANDUAN)
  File(tmp).renameTo(File(FILE_PANDUAN))
  return isi
end

local function ambilPanduan()
  local isi = bacaTeks(FILE_PANDUAN)
  if isi and isi:find("## ", 1, true) then return isi end
  local ok, hasil = pcall(unduhPanduan)
  if ok then return hasil end
  catatLog("Panduan gagal diunduh: " .. tostring(hasil))
  return nil
end

local function pecahPanduan(isi)
  local bagian = {}
  local kini = nil
  for baris in (isi .. "\n"):gmatch("([^\n]*)\n") do
    local judul = baris:match("^## (.+)$")
    if judul then
      kini = { judul = judul, baris = {} }
      bagian[#bagian + 1] = kini
    elseif kini then
      kini.baris[#kini.baris + 1] = baris
    end
  end
  for _, b in ipairs(bagian) do
    b.isi = (table.concat(b.baris, "\n"):gsub("^%s+", ""):gsub("%s+$", ""))
  end
  return bagian
end

-- Membacakan teks panjang dengan suara pemberitahuan, dipotong per paragraf
local function bacakanPanjang(teks)
  local s = setelanSuara()
  local potongan, kini = {}, ""
  for par in (teks .. "\n"):gmatch("([^\n]*)\n") do
    if par ~= "" then
      if #kini + #par > 3000 then
        potongan[#potongan + 1] = kini
        kini = par
      else
        kini = (kini == "") and par or (kini .. "\n" .. par)
      end
    end
  end
  if kini ~= "" then potongan[#potongan + 1] = kini end
  for i, ptg in ipairs(potongan) do
    local ok, hasil = pcall(bicaraDengan, s, ptg, i > 1)
    if not (ok and hasil) then
      pcall(function() service.asyncSpeak(teks) end)
      return
    end
  end
end

local function hentikanBacaan()
  pcall(function()
    local s = setelanSuara()
    if s.ttsMesin ~= "jieshuo" then
      local t = ambilTTS(s.ttsMesin)
      t.stop()
    end
  end)
end

local bukaPanduan

local function tampilBagian(bagian, i)
  local b = bagian[i]
  local ids = {}
  local d = LuaDialog(CTX)
  local isi = { LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
    { TextView, layout_width = "fill", text = b.isi },
    { Button, id = "bBacakan", text = "Bacakan bagian ini dengan suara pemberitahuan", layout_width = "fill", allCaps = false },
    { Button, id = "bDiam", text = "Berhenti membacakan", layout_width = "fill", allCaps = false },
  }
  if i < #bagian then
    table.insert(isi, { Button, id = "bLanjut", text = "Bagian berikutnya: " .. bagian[i + 1].judul, layout_width = "fill", allCaps = false })
  end
  table.insert(isi, { Button, id = "bDaftar", text = "Kembali ke daftar panduan", layout_width = "fill", allCaps = false })
  table.insert(isi, { Button, id = "bTutup", text = "Tutup panduan", layout_width = "fill", allCaps = false })
  d.View = loadlayout({ ScrollView, layout_width = "fill", layout_height = "fill", isi }, ids)
  d.setTitle("Panduan " .. i .. " dari " .. #bagian .. ": " .. b.judul)
  ids.bBacakan.onClick = function() bacakanPanjang(b.judul .. ".\n" .. b.isi) end
  ids.bDiam.onClick = function() hentikanBacaan() end
  if ids.bLanjut then
    ids.bLanjut.onClick = function()
      hentikanBacaan()
      d.hide()
      tampilBagian(bagian, i + 1)
    end
  end
  ids.bDaftar.onClick = function()
    hentikanBacaan()
    d.hide()
    bukaPanduan()
  end
  ids.bTutup.onClick = function()
    hentikanBacaan()
    d.hide()
  end
  d.show()
end

bukaPanduan = function()
  local isi = ambilPanduan()
  if not isi then
    pcall(function() service.asyncSpeak("Panduan belum terunduh. Nyalakan internet sebentar, lalu coba lagi.") end)
    return
  end
  local bagian = pecahPanduan(isi)
  local judul = {}
  for i, b in ipairs(bagian) do judul[i] = i .. ". " .. b.judul end
  pilih("Panduan penggunaan, " .. #bagian .. " bagian", judul, function(i) tampilBagian(bagian, i) end)
end

REK.cekHarian = function(paksa)
  pcall(perbaruiPustaka, false)
  cekPembaruanPlugin(paksa)
  if paksa or not File(FILE_PANDUAN).exists()
    or System.currentTimeMillis() - (tonumber(((bacaTeks(FILE_CEK_PLUGIN) or ""):match("%d+")) or "") or 0) < 60000 then
    local ok, err = pcall(unduhPanduan)
    if not ok then catatLog("Panduan gagal diperbarui: " .. tostring(err)) end
  end
end

bukaPengaturan = function()
  local s, ada = muatSetelan()
  local lanjutan = (s.modeSetelan ~= "sederhana")
  local terbuka = nil -- indeks menu yang sedang terbuka (nil = tidak ada)
  local GONE, VISIBLE = 8, 0

  -- Pecah TAMPILAN jadi bagian-bagian, satu per "judul"
  local SECS = {}
  do
    local cur
    for _, t in ipairs(TAMPILAN) do
      if t[1] == "judul" then
        cur = { judul = t[2], entri = {}, sederhana = BAGIAN_SEDERHANA[t[2]] == true }
        SECS[#SECS + 1] = cur
      elseif cur then
        cur.entri[#cur.entri + 1] = t
      end
    end
  end

  local ids = {}
  local daftarCentang = {}
  local daftarSlider = {}

  local function idEntri(t)
    if t[1] == "pilih" then return "p_" .. t[2]
    elseif t[1] == "centang" then return "c_" .. t[2]
    elseif t[1] == "slider" then return "s_" .. t[2]
    else return t[2] end
  end

  -- Bangun seluruh halaman SATU KALI. Menu disembunyikan/ditampilkan di tempat,
  -- tanpa pernah membuat jendela baru, supaya fokus pembaca layar tidak melompat.
  local isi = { LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp" }
  local ikonTerap = {}
  -- Bungkus kendali: [ikon di kiri][kendali di kanan]. Ikon di TextView tersendiri yang ditandai
  -- tak-penting untuk aksesibilitas, jadi pembaca layar hanya membaca tulisan kendalinya.
  local function brs(icId, ikon, warnaHex, spec)
    ikonTerap[#ikonTerap + 1] = { id = icId, warna = warnaHex }
    return { LinearLayout, orientation = "horizontal", layout_width = "fill", gravity = "center_vertical",
      { TextView, id = icId, text = ikon or "•", textSize = "20sp", layout_width = "40dp", gravity = "center" },
      spec }
  end
  local pengantar = "Ketuk Mulai rekam untuk merekam. Ketuk nama menu untuk membuka pengaturannya di halaman ini juga; kalau buka menu lain, yang tadi menutup sendiri. Tombol Simpan ada di bawah."
  if not ada then pengantar = "Selamat datang. " .. pengantar end
  table.insert(isi, { TextView, text = pengantar, layout_width = "fill", padding = "4dp" })
  table.insert(isi, brs("ic_bRekam", IKON.bRekam, "#E53935", { Button, id = "bRekam", text = "Mulai rekam sekarang", layout_width = "fill", allCaps = false }))
  local belumAwal = {}
  pcall(function() belumAwal = cariBelumRapi() end)
  if #belumAwal > 0 then
    table.insert(isi, { TextView, text = "Ada " .. #belumAwal .. " rekaman belum dirapikan. Buka menu Hasil dan Berbagi untuk merapikan.", layout_width = "fill", padding = "4dp" })
  end
  table.insert(isi, brs("ic_bMode", IKON.bMode, "#546E7A", { Button, id = "bMode", layout_width = "fill", allCaps = false }))

  for i, sec in ipairs(SECS) do
    local wsek = WARNA_SEKSI[sec.judul] or "#546E7A"
    table.insert(isi, brs("ic_sec_" .. i, IKON_SEKSI[sec.judul] or "📂", wsek, { Button, id = "sec_" .. i, layout_width = "fill", allCaps = false }))
    local kont = { LinearLayout, id = "isi_" .. i, orientation = "vertical", layout_width = "fill" }
    for _, t in ipairs(sec.entri) do
      if t[1] == "pilih" then
        table.insert(kont, brs("ic_p_" .. t[2], IKON[t[2]], wsek, { Button, id = "p_" .. t[2], layout_width = "fill", allCaps = false }))
      elseif t[1] == "centang" then
        table.insert(kont, brs("ic_c_" .. t[2], IKON[t[2]], wsek, { CheckBox, id = "c_" .. t[2], text = t[3], layout_width = "fill", padding = "6dp" }))
        table.insert(daftarCentang, t[2])
      elseif t[1] == "tombol" then
        table.insert(kont, brs("ic_" .. t[2], IKON[t[2]], wsek, { Button, id = t[2], text = t[3], layout_width = "fill", allCaps = false }))
      elseif t[1] == "slider" then
        table.insert(kont, brs("ic_s_" .. t[2], IKON[t[2]], wsek, { Button, id = "s_" .. t[2], layout_width = "fill", allCaps = false }))
        daftarSlider[#daftarSlider + 1] = { kunci = t[2], nama = t[3] }
      end
    end
    table.insert(isi, kont)
  end

  table.insert(isi, { TextView, text = "Tindakan", layout_width = "fill", padding = "8dp", textSize = "18sp" })
  table.insert(isi, brs("ic_bTes", IKON.bTes, "#1E88E5", { Button, id = "bTes", text = "Tes bandingkan 7 detik, sebelum dan sesudah diolah", layout_width = "fill", allCaps = false }))
  table.insert(isi, brs("ic_bSimpan", IKON.bSimpan, "#43A047", { Button, id = "bSimpan", text = "Simpan dan tutup", layout_width = "fill", allCaps = false }))
  table.insert(isi, brs("ic_bAwal", IKON.bAwal, "#F4511E", { Button, id = "bAwal", text = "Kembalikan ke pengaturan awal", layout_width = "fill", allCaps = false }))
  table.insert(isi, brs("ic_bTentang", IKON.bTentang, "#546E7A", { Button, id = "bTentang", text = "Tentang plugin", layout_width = "fill", allCaps = false }))
  table.insert(isi, brs("ic_bTutup", IKON.bTutup, "#757575", { Button, id = "bTutup", text = "Tutup tanpa menyimpan", layout_width = "fill", allCaps = false }))

  local d = LuaDialog(CTX)
  d.View = loadlayout({ ScrollView, layout_width = "fill", layout_height = "fill", isi }, ids)
  d.setTitle("Pengaturan Perekam Suara")
  -- Warnai ikon dan sembunyikan dari pembaca layar
  pcall(function()
    local Color = luajava.bindClass("android.graphics.Color")
    for _, e in ipairs(ikonTerap) do
      local v = ids[e.id]
      if v then
        pcall(function() v.setImportantForAccessibility(2) end) -- IMPORTANT_FOR_ACCESSIBILITY_NO
        pcall(function() v.setTextColor(Color.parseColor(e.warna)) end)
      end
    end
  end)

  local function segarkan()
    for _, p in ipairs(PILIHAN) do
      local b = ids["p_" .. p.kunci]
      if b then
        local lbl = labelDari(p, s[p.kunci], s)
        if p.kunci == "kunci" and s.kunci == "kalibrasi" and s.kunciTempat ~= "" then lbl = lbl .. ", terakhir " .. tostring(s.kunciTempat) end
        b.setText(p.judul .. ": " .. lbl .. ". Ketuk untuk mengganti")
      end
    end
    for _, k in ipairs(daftarCentang) do
      if ids["c_" .. k] then ids["c_" .. k].setChecked(s[k] == "1") end
    end
    for _, sl in ipairs(daftarSlider) do
      local b = ids["s_" .. sl.kunci]
      if b then b.setText(sl.nama .. ": " .. (tonumber(s[sl.kunci]) or 0) .. " persen. Ketuk untuk mengatur") end
    end
  end
  local function ambilCentang()
    for _, k in ipairs(daftarCentang) do
      if ids["c_" .. k] then s[k] = ids["c_" .. k].isChecked() and "1" or "0" end
    end
  end

  -- Layar atur slider: naik/turun dengan tombol volume atau tombol di layar, nilai diucapkan.
  local function aturSlider(kunci, nama)
    local nilai = tonumber(s[kunci]) or 0
    local langkah = tonumber(s.langkahSlider) or 2
    local idS = {}
    local dS = LuaDialog(CTX)
    dS.View = loadlayout({ ScrollView, layout_width = "fill", layout_height = "fill",
      { LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
        { TextView, id = "bacaS", layout_width = "fill", textSize = "18sp" },
        { Button, id = "naikS", text = "Naik", layout_width = "fill", allCaps = false },
        { Button, id = "turunS", text = "Turun", layout_width = "fill", allCaps = false },
        { Button, id = "nolS", text = "Matikan, jadikan 0 persen", layout_width = "fill", allCaps = false },
        { Button, id = "simpanS", text = "Simpan dan tutup", layout_width = "fill", allCaps = false },
      } }, idS)
    dS.setTitle(nama)
    local function tampil(ucap)
      idS.bacaS.setText(nama .. ": " .. nilai .. " persen. Tekan tombol volume, atau tombol Naik dan Turun, untuk mengubah. Langkah " .. langkah .. " persen.")
      if ucap then bicara(nilai .. " persen") end
    end
    local function ubah(arah)
      nilai = nilai + arah * langkah
      if nilai < 0 then nilai = 0 end
      if nilai > 100 then nilai = 100 end
      tampil(true)
    end
    idS.naikS.onClick = function() ubah(1) end
    idS.turunS.onClick = function() ubah(-1) end
    idS.nolS.onClick = function() nilai = 0; tampil(true) end
    idS.simpanS.onClick = function()
      s[kunci] = tostring(nilai)
      if EFEK_KUNCI[kunci] then s.presetCantik = "sendiri"; s.olah = "1"; s.skenario = "bebas" end
      pcall(function() dS.hide() end); segarkan()
      bicara(nama .. " disetel " .. nilai .. " persen")
    end
    -- Coba tangkap tombol volume (kalau Jieshuo atau sistem tidak merebutnya)
    pcall(function()
      local lis = luajava.createProxy("android.content.DialogInterface$OnKeyListener", {
        onKey = function(dlg, keyCode, event)
          local kc = tonumber(tostring(keyCode)) or 0
          if kc == 24 or kc == 25 then
            local act = 0
            pcall(function() act = tonumber(tostring(event.getAction())) or 0 end)
            if act == 0 then ubah(kc == 24 and 1 or -1) end
            return true
          end
          return false
        end
      })
      dS.setOnKeyListener(lis)
    end)
    tampil(false)
    dS.show()
    local function dorong()
      pcall(function() idS.bacaS.performAccessibilityAction(64, nil) end)
      pcall(function() idS.bacaS.sendAccessibilityEvent(8) end)
    end
    nanti(150, dorong); nanti(400, dorong)
  end

  -- Perbarui apa yang tampak: header sesuai mode, isi menu hanya yang terbuka.
  local function aturTampak()
    for i, sec in ipairs(SECS) do
      local tampilMenu = lanjutan or sec.sederhana
      pcall(function() ids["sec_" .. i].setVisibility(tampilMenu and VISIBLE or GONE) end)
      local buka = (terbuka == i) and tampilMenu
      pcall(function() ids["isi_" .. i].setVisibility(buka and VISIBLE or GONE) end)
      if terbuka == i then
        ids["sec_" .. i].setText("Menu " .. sec.judul .. ", terbuka. Ketuk untuk menutup")
      else
        ids["sec_" .. i].setText("Menu " .. sec.judul .. ". Ketuk untuk membuka")
      end
    end
    if lanjutan then
      ids.bMode.setText("Mode: Lanjutan, semua menu. Ketuk untuk Sederhana")
    else
      ids.bMode.setText("Mode: Sederhana, menu penting saja. Ketuk untuk Lanjutan")
    end
  end

  -- Pindahkan fokus pembaca layar ke sebuah id: dorongan ganda, diulang sekali.
  -- Kalau tidak nyangkut pun, kursor tetap diam di tempat (tidak ada jendela baru).
  local function pindahFokus(id)
    local v = id and ids[id]
    if not v then return end
    local function dorong()
      pcall(function() v.performAccessibilityAction(64, nil) end) -- ACTION_ACCESSIBILITY_FOCUS
      pcall(function() v.sendAccessibilityEvent(8) end)           -- TYPE_VIEW_FOCUSED
      pcall(function() v.requestFocus() end)
    end
    nanti(120, dorong)
    nanti(350, dorong)
  end

  -- ---- Handler kontrol (semua kontrol sudah ada sejak awal) ----
  for _, p in ipairs(PILIHAN) do
    local b = ids["p_" .. p.kunci]
    if b then
      b.onClick = function()
        ambilCentang()
        if p.dinamis then
          local ok, nilai, label
          if p.kunci == "ttsMesin" then
            ok, nilai, label = pcall(daftarMesin)
          else
            ok, nilai, label = pcall(daftarSuara, s.ttsMesin)
          end
          if not ok or not nilai then
            pcall(function() service.asyncSpeak("Mesin suara sedang disiapkan. Coba lagi sebentar.") end)
            if not ok then catatLog("Daftar " .. p.judul .. " gagal: " .. tostring(nilai)) end
            return
          end
          pilih(p.judul, label, function(i)
            s[p.kunci] = nilai[i]
            s[p.kunci .. "Nama"] = label[i]
            if p.kunci == "ttsMesin" then
              s.ttsSuara, s.ttsSuaraNama = "otomatis", "Otomatis, bahasa Indonesia"
              if nilai[i] ~= "jieshuo" then pcall(ambilTTS, nilai[i]) end
            end
            segarkan()
            pcall(function() service.asyncSpeak(p.judul .. ", " .. label[i]) end)
          end)
          return
        end
        pilih(p.judul, p.label, function(i)
          s[p.kunci] = p.nilai[i]
          local ucap = p.judul .. ", " .. p.label[i]
          if p.kunci == "presetCantik" then
            if PRESET[p.nilai[i]] then
              for k, v in pairs(PRESET[p.nilai[i]]) do s[k] = v end
              if p.nilai[i] ~= "mati" then s.olah = "1" end
              s.skenario = "bebas"
              ucap = ucap .. ". Semua slider efek disesuaikan."
            end
          elseif p.kunci == "skenario" and SKENARIO[p.nilai[i]] then
            local sk = SKENARIO[p.nilai[i]]
            if sk.gaya and GAYA[sk.gaya] then for k, v in pairs(GAYA[sk.gaya]) do s[k] = v end end
            if sk.efek and PRESET[sk.efek] then for k, v in pairs(PRESET[sk.efek]) do s[k] = v end end
            for k, v in pairs(sk) do if k ~= "efek" then s[k] = v end end
            if sk.efek then s.presetCantik = sk.efek end
            s.olah = "1"
            ucap = ucap .. ". Semua setelan disesuaikan untuk skenario ini."
          elseif p.kunci == "gaya" and GAYA[p.nilai[i]] then
            for k, v in pairs(GAYA[p.nilai[i]]) do s[k] = v end
            s.olah = "1"
            s.skenario = "bebas"
            ucap = ucap .. ". Pengaturan pengolah suara disesuaikan."
          elseif KUNCI_GAYA[p.kunci] and s.gaya ~= "sendiri" then
            s.gaya = "sendiri"
            s.skenario = "bebas"
            ucap = ucap .. ". Gaya suara menjadi Atur sendiri."
          elseif (p.kunci == "mikSumber" or p.kunci == "kunci" or p.kunci == "kunciKuat"
              or p.kunci == "jarakMasuk" or p.kunci == "air" or p.kunci == "saluran") and s.skenario ~= "bebas" then
            s.skenario = "bebas"
          elseif p.kunci == "ttsJalur" and (p.nilai[i] == "dering" or p.nilai[i] == "notifikasi") then
            local okR, mode = pcall(function() return bulat(service.getSystemService(Context.AUDIO_SERVICE).getRingerMode()) end)
            if okR and mode ~= 2 then
              ucap = ucap .. ". Perhatian, HP sedang senyap atau getar, jadi suara di jalur ini tidak akan terdengar."
            else
              ucap = ucap .. ". Jalur ini ikut diam kalau HP disenyapkan."
            end
          end
          segarkan()
          bicara(ucap)
        end)
      end
    end
  end

  for _, sl in ipairs(daftarSlider) do
    local b = ids["s_" .. sl.kunci]
    if b then b.onClick = function() ambilCentang(); aturSlider(sl.kunci, sl.nama) end end
  end

  if ids.c_ratakan then
    ids.c_ratakan.onClick = function()
      ambilCentang()
      if s.gaya ~= "sendiri" then
        s.gaya = "sendiri"
        s.skenario = "bebas"
        segarkan()
        bicara("Gaya suara menjadi Atur sendiri.")
      end
    end
  end

  if ids.bPerbarui then
    ids.bPerbarui.onClick = function()
      bicara("Memeriksa pengolah suara.")
      nanti(800, function()
        local ok, siap, baru, nomor = pcall(perbaruiPustaka, true)
        if not ok then
          gagal("Pemeriksaan gagal", siap)
        elseif baru then
          bicara("Pengolah suara diperbarui ke nomor " .. tostring(nomor) .. ".")
        elseif siap then
          bicara("Pengolah suara sudah yang terbaru, nomor " .. tostring(nomor) .. ".")
        else
          bicara("Pengolah suara belum bisa diunduh. Periksa internet.")
        end
      end)
    end
  end

  if ids.bPanduan then ids.bPanduan.onClick = function() bukaPanduan() end end

  if ids.bCobaMik then
    ids.bCobaMik.onClick = function()
      ambilCentang()
      pcall(simpanSetelan, s)
      d.hide()
      cobaMikrofon(s)
    end
  end

  if ids.bRapikan then
    ids.bRapikan.onClick = function()
      if REK.aktif then
        bicara("Merapikan hanya bisa saat tidak merekam.")
        return
      end
      ambilCentang()
      pcall(simpanSetelan, s)
      local belum = cariBelumRapi()
      if #belum == 0 then
        bicara("Tidak ada rekaman yang belum dirapikan.")
        return
      end
      d.hide()
      pilih("Ada " .. #belum .. " rekaman belum dirapikan", {
        "Rapikan semua sekarang",
        "Batal",
      }, function(i)
        if i == 1 then rapikanSemua(belum, s) end
      end)
    end
  end

  if ids.bTesSuara then
    ids.bTesSuara.onClick = function()
      ambilCentang()
      local contoh = "Ini contoh suara pemberitahuan Perekam Suara Jieshuo."
      local ok, hasil = pcall(bicaraDengan, s, contoh)
      if not (ok and hasil) then
        if s.ttsMesin == "jieshuo" then
          pcall(function() service.asyncSpeak(contoh) end)
        else
          if not ok then catatLog("Tes suara gagal: " .. tostring(hasil)) end
          pcall(function() service.asyncSpeak("Mesin suara sedang disiapkan. Coba lagi sebentar.") end)
        end
      end
    end
  end

  if ids.bKalibrasi then
    ids.bKalibrasi.onClick = function()
      if REK.aktif then
        bicara("Kalibrasi hanya bisa saat tidak merekam.")
        return
      end
      ambilCentang()
      pcall(simpanSetelan, s)
      d.hide()
      local salinan = salin(s)
      salinan.olah = "1"
      salinan.neuralRekam = "mati" -- kalibrasi harus mengukur suara mentah, bukan hasil neural
      salinan.air = "mati"         -- begitu pula mode air
      if not izinLokasi() then catatLog("Kalibrasi tanpa izin lokasi") end
      bicara("Kalibrasi. Letakkan HP di posisi yang akan dipakai. Setelah bunyi, diam 5 detik. Begitu HP bergetar, bicara biasa selama 10 detik.")
      nanti(8000, function() mulaiRekam(salinan, "kal") end)
    end
  end

  if ids.bTempat then
    ids.bTempat.onClick = function()
      d.hide()
      local ok, err = pcall(bukaTempat)
      if not ok then gagal("Daftar tempat gagal dibuka", err) end
    end
  end

  if ids.bFormatHP then
    ids.bFormatHP.onClick = function()
      bicara("Memeriksa format yang didukung.")
      nanti(300, function()
        local L = cekFormatHP()
        for _, x in ipairs(L) do catatLog("Format HP: " .. x) end
        tampilTeks("Format yang didukung HP ini", table.concat(L, "\n"))
      end)
    end
  end

  if ids.bStatusFitur then
    ids.bStatusFitur.onClick = function()
      bicara("Menyiapkan laporan status fitur.")
      nanti(400, function()
        local L = laporanStatusFitur(s)
        catatLog("Laporan status fitur:")
        for _, x in ipairs(L) do catatLog("  " .. x) end
        tampilTeks("Status fitur, apa yang dipakai", table.concat(L, "\n"))
      end)
    end
  end

  if ids.bPeriksaHP then
    ids.bPeriksaHP.onClick = function()
      if REK.aktif then
        bicara("Pemeriksaan HP hanya bisa saat tidak merekam.")
        return
      end
      bicara("Memeriksa kemampuan HP. Mohon tunggu sekitar 5 detik.")
      nanti(1500, function()
        local L = cekKemampuan()
        for _, x in ipairs(L) do catatLog("Periksa HP: " .. x) end
        tampilTeks("Kemampuan HP", table.concat(L, "\n"))
      end)
    end
  end

  if ids.bLaporan then
    ids.bLaporan.onClick = function()
      if REK.aktif then
        bicara("Laporan hanya bisa dibuat saat tidak merekam.")
        return
      end
      ambilCentang()
      pcall(simpanSetelan, s)
      d.hide()
      bicara("Menyiapkan laporan. Mohon tunggu sekitar 5 detik.")
      nanti(1500, function()
        local teks, model = buatLaporan()
        local ok = pcall(kirimEmail, "Laporan Perekam Suara Jieshuo " .. VERSI .. ", " .. model, teks)
        if ok then
          bicara("Laporan siap di aplikasi email. Periksa, lalu tekan kirim.")
        else
          bicara("Aplikasi email tidak ditemukan. Laporan disimpan di folder jieshuo, PerekamBangJoni, file laporan.")
        end
      end)
    end
  end

  if ids.bPerbaruiPlugin then
    ids.bPerbaruiPlugin.onClick = function()
      d.hide()
      bicara("Memeriksa pembaruan plugin dan pengolah suara.")
      nanti(800, function()
        pcall(perbaruiPustaka, true)
        cekPembaruanPlugin(true)
        pcall(unduhPanduan)
      end)
    end
  end

  ids.bTes.onClick = function()
    if REK.aktif then
      bicara("Tes tidak bisa dilakukan saat sedang merekam.")
      return
    end
    ambilCentang()
    pcall(simpanSetelan, s)
    d.hide()
    bicara("Pengaturan disimpan. Tes segera dimulai. Diam 2 detik dulu, lalu bicaralah.")
    local salinan = salin(s)
    nanti(4500, function() mulaiRekam(salinan, true) end)
  end

  ids.bTentang.onClick = function() tentang() end

  ids.bSimpan.onClick = function()
    ambilCentang()
    local ok, err = pcall(simpanSetelan, s)
    d.hide()
    if not ok then gagal("Pengaturan gagal disimpan", err) return end
    if REK.aktif then
      bicara("Pengaturan disimpan. Berlaku untuk rekaman berikutnya.")
    else
      bicara("Pengaturan disimpan. Jalankan plugin lagi untuk mulai merekam.")
    end
  end

  ids.bAwal.onClick = function()
    for k, v in pairs(AWAL) do s[k] = v end
    segarkan()
    bicara("Dikembalikan ke pengaturan awal. Ketuk Simpan dan tutup untuk menyimpan.")
  end

  ids.bTutup.onClick = function()
    d.hide()
    bicara("Ditutup tanpa menyimpan.")
  end

  ids.bRekam.onClick = function()
    ambilCentang()
    pcall(simpanSetelan, s)
    if s.tawarKal == "1" then
      pilih("Sebelum merekam", { "Kalibrasi dulu, 15 detik", "Langsung rekam" }, function(i)
        d.hide()
        if i == 1 then
          local salinan = salin(s)
          salinan.olah = "1"
          salinan.neuralRekam = "mati"
          salinan.air = "mati"
          if not izinLokasi() then catatLog("Kalibrasi tanpa izin lokasi") end
          bicara("Kalibrasi. Letakkan HP di posisi yang akan dipakai. Setelah bunyi, diam 5 detik. Begitu HP bergetar, bicara biasa selama 10 detik.")
          nanti(8000, function() mulaiRekam(salinan, "kal") end)
        else
          mulaiRekam(s, false)
        end
      end)
    else
      d.hide()
      mulaiRekam(s, false)
    end
  end

  ids.bMode.onClick = function()
    ambilCentang()
    lanjutan = not lanjutan
    s.modeSetelan = lanjutan and "lanjutan" or "sederhana"
    if terbuka and not (lanjutan or SECS[terbuka].sederhana) then terbuka = nil end
    aturTampak()
    pindahFokus("bMode")
  end

  for i in ipairs(SECS) do
    if ids["sec_" .. i] then
      ids["sec_" .. i].onClick = function()
        ambilCentang()
        if terbuka == i then
          terbuka = nil
          aturTampak()
          pindahFokus("sec_" .. i) -- menu ditutup, kursor diam di nama menu itu
        else
          terbuka = i
          aturTampak()
          local e1 = SECS[i].entri[1]
          pindahFokus((e1 and idEntri(e1)) or ("sec_" .. i)) -- menu dibuka, kursor ke item pertama
        end
      end
    end
  end

  segarkan()
  aturTampak()
  d.show()
end

local function lanjutkan(R, ucapan)
  -- Suara pemberitahuan selesai dulu, baru rekaman dilanjutkan
  R.melanjutkan = true
  ucapkanLaluTunggu(ucapan, function()
    if REK.R == R and R.hidup then
      R.jeda = false
      R.melanjutkan = false
      catatLog("Rekaman dilanjutkan")
    end
  end)
end

local function menuKontrol()
  local R = REK.R
  local now = System.currentTimeMillis()
  -- Langsung jeda supaya suara saat memilih menu tidak ikut terekam
  local titik = R.ditulis / R.bpd
  if not R.jeda then
    R.jeda = true
    catatLog("Dijeda otomatis karena menu dibuka, pada " .. formatJam(titik))
  end
  R.melanjutkan = false
  R.jedaIngat = now + 60000
  local judul = "Rekaman dijeda di " .. formatDurasi(titik)
  if R.jedaTelepon then judul = judul .. ", sedang ada telepon" end
  local daftar = {
    "Lanjutkan rekaman",
    "Berhenti dan simpan",
    "Tandai bagian penting, lalu lanjutkan",
    "Berapa lama sudah merekam, lalu lanjutkan",
    "Batalkan dan hapus rekaman",
    "Tutup (tetap dijeda)",
  }
  pilih(judul, daftar, function(i)
    if REK.R ~= R then return end
    if i == 1 then
      lanjutkan(R, "Dilanjutkan.")
    elseif i == 2 then
      berhentiSimpan()
    elseif i == 3 then
      table.insert(R.tanda, titik)
      catatLog("Tanda " .. (#R.tanda) .. " pada " .. formatJam(titik))
      lanjutkan(R, "Tanda " .. #R.tanda .. " pada " .. formatDurasi(titik) .. ". Dilanjutkan.")
    elseif i == 4 then
      local t = "Sudah merekam " .. formatDurasi(titik)
      if #R.tanda > 0 then t = t .. ", " .. #R.tanda .. " tanda" end
      lanjutkan(R, t .. ". Dilanjutkan.")
    elseif i == 5 then
      pilih("Yakin hapus rekaman ini?", { "Tidak, kembali ke menu", "Ya, hapus rekaman" }, function(j)
        if REK.R ~= R then return end
        if j == 2 then
          batalkan()
          bicara("Rekaman dibatalkan dan dihapus.")
        else
          menuKontrol()
        end
      end)
    elseif i == 6 then
      R.jedaIngat = System.currentTimeMillis() + 300000
      catatLog("Rekaman ditutup, tetap dijeda oleh pengguna")
      bicara("Ditutup, rekaman tetap dijeda. Jalankan ekstensi lagi untuk melanjutkan.")
    end
  end)
end

REK.bukaMenu = function()
  if REK.aktif and REK.R and not REK.R.tes then menuKontrol() end
end

-- =====================================================
-- JALUR UTAMA
-- =====================================================
local function utama()
  if not REK.handler then REK.handler = Handler(Looper.getMainLooper()) end
  pcall(function()
    local st = setelanSuara()
    if st.ttsMesin ~= "jieshuo" then ambilTTS(st.ttsMesin) end
  end)

  if REK.aktif and REK.R then
    local R = REK.R
    if R.tes then
      bicara("Tes mikrofon sedang berjalan.")
      return
    end
    -- Dijalankan dua kali cepat: batalkan dan buka pengaturan
    if System.currentTimeMillis() - R.mulaiMs < 2000 then
      batalkan()
      bicara("Rekaman dibatalkan. Membuka pengaturan.")
      bukaPengaturan()
      return
    end
    menuKontrol()
    return
  end

  -- Rekaman masih berjalan di ingatan plugin yang lama: kirim perintah buka menu ke sana
  local okD, detakTerakhir = pcall(function()
    return tonumber(tostring(System.getProperties().get("bangjoni.perekam.detak") or "0")) or 0
  end)
  if okD and System.currentTimeMillis() - detakTerakhir < 3000 then
    pcall(function() System.getProperties().put("bangjoni.perekam.perintah", "menu") end)
    catatLog("Rekaman masih berjalan di ingatan plugin yang lama, perintah buka menu dikirim")
    return
  end

  pcall(pulihkan)

  local s, ada = muatSetelan()
  if not ada then
    pilih("Selamat datang di Perekam Suara Jieshuo", { "Buka panduan penggunaan dulu", "Langsung ke pengaturan" }, function(i)
      bukaPengaturan()
      if i == 1 then bukaPanduan() end
    end)
    return
  end
  -- Buka beranda Pengaturan. Tombol Mulai rekam ada paling atas di sana.
  -- Plugin tidak langsung merekam saat dibuka.
  bukaPengaturan()
end

local ok, err = xpcall(utama, function(e)
  if debug and debug.traceback then return debug.traceback(tostring(e)) end
  return tostring(e)
end)
if not ok then gagal("Terjadi kesalahan", err) end
return true
