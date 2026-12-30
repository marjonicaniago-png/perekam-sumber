# Catatan Pengembangan — Perekam Suara Jieshuo

Berkas ini ada di repo privat (perekam-sumber). Isinya riwayat versi dan
daftar rencana, supaya tidak ada yang tercecer lintas waktu. Tidak menyentuh
kode plugin, jadi aman.

Alur rilis: sunting `src/perekam.lua` → GitHub Action mengunci →
terbit ke repo publik (pengolah-suara-jieshuo) → perbarui di HP.
Mesin DSP ada di `Pengolah.java` (repo publik), dibangun jadi `pengolah.dex`;
nomornya = nomor run build, dan plugin butuh minimal `NOMOR_PENGOLAH_MIN`.

## Riwayat versi plugin

- 3.5–3.6: Pembersih dalam (peredam bising offline, NR spektral).
- 3.7: Perbaiki galat di HP (byte[] tidak punya .length di AndroLua).
- 3.8: Pemotong deru rendah, tawaran Bagikan, getar diperkuat.
- 3.9: Tingkat jeda dengar langsung (sempat bikin pantauan sunyi).
- 3.10: EQ kejelasan mik jepit + leveler lembut.
- 3.11: Perbaiki pantauan, pemilih sumber mik, Coba mikrofon, peringatan.
- 3.12: Perbaiki baca versi pengolah ("3.10" terbaca benar); dengar langsung
  hidup lagi (kabel & Bluetooth); ketukan pantau 15→10 ms.
- 3.13: Jarak suara masuk (longgar..sangat dekat), Utamakan suara manusia,
  leveler keras-rata di pembersih.
- 3.14: Tawaran "Dengar dulu" sebelum dibersihkan, dengan tombol berhenti.
- 3.15: Profil bunyi di log (lantai, pita, jenis bunyi, sifat).
- 3.16: Ukur kemampuan HP lengkap (latensi rendah, sumber mik, efek, format
  FLAC/AMR) + alat tersambung (BT/kabel/USB) beserta spesifikasinya.
- 3.17: Seri & fitur Bluetooth HP; nama earphone di catatan tiap rekaman.
- 3.18: Opus keluar .ogg; tawaran Bagikan selalu muncul (dibersihkan/tidak);
  hasil bersih ikut format sumber.
- 3.19: Bagikan mengubah Opus (.ogg) ke M4A dulu agar main di WhatsApp
  (salin langsung, tanpa olah), lewat `kirimBagikan`.
- 3.20: Paket Navigasi (versi awal, tata letak kurang pas). Setelan jadi menu
  terpisah per halaman — ternyata bukan yang diminta.
- 3.21: Paket Navigasi diperbaiki. Buka plugin langsung ke beranda Pengaturan
  (tidak langsung merekam); tombol Mulai rekam ada paling atas. 8 menu
  akordeon: ketuk nama menu, isinya buka di halaman yang sama; buka menu lain,
  yang tadi menutup sendiri (satu terbuka sekali). Satu tombol Simpan di bawah
  (bukan per menu). Mode Sederhana/Lanjutan. Dengar langsung latensi rendah
  opsional (hanya earphone kabel, AudioTrack cepat, otomatis balik ke cara
  lama kalau HP tak dukung). Tombol "Format yang didukung HP ini" di menu
  Perekaman. Hanya plugin, pengolah tetap dex 15.
- 3.22: Fokus pembaca layar tidak lari ke atas lagi. Saat satu menu dibuka,
  kursor Jieshuo dipindah ke item pertama di dalam menu itu; saat menu
  ditutup, kursor balik ke nama menu itu (pakai ACTION_ACCESSIBILITY_FOCUS,
  jeda 150 ms setelah halaman tersusun). Hanya plugin, pengolah tetap dex 15.
- 3.23: Beranda akordeon dibangun sekali di SATU jendela; buka/tutup menu cuma
  menyembunyikan/menampilkan isinya di tempat (setVisibility), tidak pernah
  membuat jendela baru. Ini akar perbaikan fokus: kursor Jieshuo tidak punya
  alasan melompat ke atas. Pindah fokus ke item pertama pakai dorongan ganda
  (ACTION_ACCESSIBILITY_FOCUS + TYPE_VIEW_FOCUSED + requestFocus), diulang pada
  120 dan 350 ms. Jaring pengaman: kalaupun dorongan gagal, kursor tetap diam
  di nama menu yang diketuk, tidak melompat. Hanya plugin, pengolah tetap dex 15.

- 3.27: Penyaring neural SAAT MEREKAM (percobaan), di pengolah 3.17 = dex 17.
  Kelas NeuralRT per saluran jadi tahap paling depan di proses(), olah blok 480
  sampel, jeda ~10 ms, campur kering/basah. Diuji: pada kekuatan penuh keluarannya
  sama dengan Neural batch (yang cocok dengan C), SNR 237 dB. Default mati; hanya
  48 kHz; kalibrasi otomatis mematikannya. Setelan "Penyaring neural saat merekam"
  di menu Pengendalian Kebisingan. Butuh dex 17 (NOMOR_PENGOLAH_MIN naik ke 17).
- 3.26: Tombol "Laporan status fitur" di menu Profil dan Sistem. Untuk tiap
  kemampuan (efek bawaan, pengolahan software, neural, pemantauan, format,
  Bluetooth) ditandai DIPAKAI / tersedia belum dipakai / tidak didukung, plus
  ringkasan jumlah. Ikut tercatat di log. Catatan jujur: Loudness Enhancer &
  DynamicsProcessing itu efek keluaran (pemantauan), bukan untuk file; codec
  Bluetooth aktif terkunci Android; FLAC tak punya wadah mudah. Hanya plugin.
- 3.25: Catatan log untuk penyaring neural: tulis "Penyaring neural AKTIF ...
  kekuatan ..., 48 kHz" saat jalan, atau "dilewati: ... bukan 48 kHz" / "gagal
  dinyalakan" supaya bisa diperiksa dari log. Hanya plugin.
- 3.24: Penyaring neural (RNNoise) bisa dipilih saat merapikan. Setelan baru
  "neural" (mati/ringan/sedang/penuh) di menu Hasil dan Berbagi. Butuh pengolah
  dex >= 16 (NOMOR_PENGOLAH_MIN naik ke 16). Mesin RNNoise ada di pengolah 3.16.

## Penyaring neural (RNNoise klasik v0.1.1), di pengolah 3.16 = dex 16

- Diport dari xiph/rnnoise tag v0.1.1 (bobot model ikut di repo, situs unduhan
  model xiph diblokir). Port Java diverifikasi lawan versi C asli: SNR 97-102 dB,
  beda hanya di pembulatan 16-bit (tak terdengar).
- Dipasang sebagai TAHAP DEPAN di PembersihDalam (jalur rapikan/offline), bukan
  saat merekam langsung. Hanya aktif pada 48 kHz. Kekuatan = campur kering/basah
  (ringan 0.55, sedang 0.80, penuh 1.0). Bobot ditanam sebagai base64 (3 potongan).
- Belum: jalur real-time saat merekam (kalau mau), dan MP3 (butuh encoder Java LAME).

## Riwayat nomor pengolah (dex)

- 10 = plugin 3.6, 11 = 3.8, 12 = 3.10, 13 = 3.13,
  14 = 3.14 (profil bunyi), 15 = 3.15 (mode salin langsung `buatLewat`),
  16 = 3.16 (penyaring neural RNNoise).

## Rencana berikutnya

### Paket navigasi (satu paket, diuji langsung di HP)
- Gestur pintar: saat diam, satu gestur membuka panel dengan tombol Rekam di
  atas; tombol Rekam menutup panel lalu merekam. Saat merekam, gestur menjeda.
  Catatan: alur ini terjalin dengan pemulihan rekaman & jaring pengaman,
  harus hati-hati.
- Rombak setelan jadi 8 menu, tiap menu ada penjelasan, mode Sederhana &
  Lanjutan. Pakai mekanisme `pilih` yang sudah ada agar aksesibilitas terjaga.
- Dengar langsung kabel latensi rendah: jalur AudioTrack cepat (FAST), tetapi
  ini jalur yang dulu bikin sunyi di 3.9 — buat sebagai pilihan (default mati)
  dengan cadangan otomatis ke cara klasik.

### Penyaring neural (proyek tersendiri, lebih besar)
- Buang air mengalir & bising mirip suara yang menempel di bawah suara.
  HP sanggup (pemakaian tenaga ~2–4%). Model gaya RNNoise di dex.

### Tambahan kecil
- Daftar format menyesuaikan encoder yang didukung HP.
- Pertimbangkan keluaran AMR-WB (3GPP) / FLAC bila wadahnya didukung.
- Codec & baterai Bluetooth (best-effort, sering terkunci izin).

## Batas yang tidak bisa ditawar
- Jeda earphone Bluetooth ~200 ms, sifat Bluetooth; hanya kabel yang bisa pendek.
- Audio internal perangkat tidak bisa direkam dari plugin (perlu izin rekam layar).
- Pengujian di HP sungguhan (suara, gestur, WhatsApp) hanya bisa dilakukan pengguna.

## 3.28 (pengolah dex 18)
- Mode air/kerumunan: spectral subtraction (STFT 512/256 akar-Hann, gain Wiener decision-directed, estimasi lantai bising naik-lambat turun-cepat). Pelengkap neural untuk air/kerumunan yang neural lemah. Divalidasi: FFT vs DFT 1e-13, rekonstruksi 235 dB, bising turun ~3/5/8 dB (ringan/sedang/penuh), suara terjaga.
- Skenario rekam (Kajian/Wawancara/Tutorial/Nasyid): paket cepat sumber mik + pengunci + jarak + gema + gaya. Tutorial = cara speaker-pickup (AEC mati, pengunci mati) karena audio TTS internal tidak bisa ditangkap dari plugin.
- Menu jeda: buang "Pengaturan", tambah "Tutup (tetap dijeda)"; buka ulang ekstensi langsung tampil menu jeda dengan "Lanjutkan rekaman" di atas.

## 3.29 (pengolah dex 19)
- Mode air belajar-cepat: ~0,7 detik pertama adaptasi bising kencang lalu mengunci, jadi bersih sejak awal (tidak perlu dirapikan). Divalidasi: awal 0,5 dtk sudah turun kuat, suara tetap terjaga.
- Keluaran MP3: format "mp3" merekam WAV lalu diubah ke MP3 memakai java-lame (LGPL, murni Java, tanpa NDK). Encoder streaming (potong per langkah lewat handler) supaya layar tak beku; gagal apa pun jatuh ke WAV. Divalidasi di JVM: mono/stereo benar (128 kbps = ukuran tepat), 60 dtk ~23x realtime.
- NOMOR_PENGOLAH_MIN naik ke 19 (LAME ada di dex 19).

## 3.30 (pengolah dex 20)
- PERBAIKAN PENTING MP3: skala PCM ke LAME salah (nilai int16 apa adanya) membuat MP3 senyap; kini dikali 65536 sesuai harapan encodeBuffer float. Diverifikasi dengan DECODE kembali (ffmpeg volumedetect): mean -14 dB, bukan senyap.
- Log dirapikan: baris "Mulai rekaman" menampilkan "mp3 (direkam WAV dulu)"; baris "Pengolah suara aktif" kini mencantumkan status mode air dan neural rekam.
- NOMOR_PENGOLAH_MIN naik ke 20 (mewajibkan dex MP3 yang sudah diperbaiki).

## 3.31 (pengolah dex 20)
- Hapus kata "percobaan" dari label dan laporan status untuk Penyaring neural saat merekam dan Mode air/kerumunan (fitur sudah terbukti jalan). Keterangan jeda/panas/48 kHz tetap.

## 3.32 (pengolah dex 20)
- Tambah AGC V2 (perata volume otomatis): efek vendor Samsung "Automatic Gain Control V2" dipasang ke sesi AudioRecord lewat UUID (luajava.newInstance). Setelan centang "agc2", default mati. Gagal/tidak didukung dilaporkan rapi (jalur tersembunyi Android bisa ditolak di Android baru). Status report menambah baris AGC V2.

## 3.33 (pengolah dex 20)
- Kalibrasi jadi 15 detik (5 diam + 10 bicara), dengan getar aba-aba di detik 5 (jatuh di sela antar-jendela, tak mengotori ukuran). Jendela diam 1.0-4.8, bicara 5.5-14.8.
- Kalibrasi pintar kini juga menyetel Mode air (deteksi bising lebar/air-kerumunan), Pengurang desis (pita tinggi), dan kekerasan (penguat digital dari tingkat suara terukur). Disimpan & diterapkan per tempat.
- Tawaran kalibrasi sebelum merekam: centang "tawarKal"; tekan Mulai rekam -> tanya "Kalibrasi dulu 15 detik" atau "Langsung rekam".

## 3.34 (pengolah dex 20)
- Ikon dan warna pada pengaturan: tiap baris jadi [ikon kiri][kendali kanan]. Ikon di TextView tersendiri, importantForAccessibility=NO, jadi Jieshuo hanya membaca tulisan kendalinya. Warna per kelompok (section) untuk low vision. ID kendali tak berubah, fokus accordion tetap. Ikon lebar tetap 40dp agar tak terdesak; pewarnaan via Color.parseColor, semua dibungkus pcall.

## 3.35 (pengolah dex 21)
- Narasi TTS bersih otomatis (mode tutorial). Pengintai fokus di Lua: tiap 300 ms baca service.getRootInActiveWindow():findFocus(FOCUS_ACCESSIBILITY=2) (fallback FOCUS_INPUT=1), ambil getText() atau getContentDescription(), saring teks bantuan Jieshuo ("ucapkan nama kontak/putar/saran") + spasi berlebih, dedup berurutan, lewati paket com.nirenr.talkman kecuali narasiMenu=1.
- Teks baru -> t.synthesizeToFile ke FOLDER_DATA/narasi{0..4}.wav (mesin/suara/kecepatan mengikuti setelan pemberitahuan; jieshuo -> bawaan). Tunggu ukuran berkas stabil, lalu R.olah.narasiTambahWav(path).
- Sisi dex (Pengolah.java, VERSI 3.19): Narator. narasiTambahWav parse WAV 16-bit -> downmix mono -> resample linear ke sr (48k) -> FIFO (ArrayDeque, synchronized, flag narAktif). Dicampur di proses(): nar = narAmbil() ditambah ke tiap kanal SESUDAH jalur tunda (tak ikut fade), juga ke monRing (pemantauan). narasiReset saat mulai/berhenti. narasiGain default 1.0. Batas WAV 60 detik.
- Mulai narasi setelah pemberitahuan mulai rekam selesai; butuh R.olah (pengolah aktif). Jeda/telepon menjeda narasi. Peringatan di pemberitahuan: sarankan earphone.
- Setelan baru: narasi (mati/hidup), narasiMenu (0/1, centang di Sumber Audio). Skenario baru "tutorialnarasi" (narasi hidup, mic otomatis, kunci halus, aec on). Laporan status fitur menambah bagian NARASI TUTORIAL.
- Uji: JVM TestNar (WAV 24k -> mix + resample, RMS cocok, senyap di luar narasi). Harness 57/57 (ekspektasi panduan diperbarui ke 20 bagian). Lock round-trip 57/57.

## 3.36 (pengolah dex 22)
- Narasi lebih responsif. Masalah sebelumnya: antrean narasi menumpuk dan diputar sampai habis, jadi tertinggal saat fokus pindah cepat.
- Mode potong (default): tiap teks fokus baru, Lua panggil R.olah.narasiKosong() lebih dulu -> antrean + yang sedang diputar dibuang, lalu kalimat terkini disintesis. Narasi selalu ikut posisi sekarang. Setelan narasiGaya: potong / antre.
- Penyerahan WAV lebih gesit: mulai cek 60 ms, interval 50 ms (dulu 150/80). Pengintai fokus 300->180 ms.
- Statistik diagnostik di dex: narMasuk, narDipotong, narMaxAntre (+ getter narasiStatMasuk/Dipotong/MaxAntre, nol saat narasiReset). Lua ukur jeda sintesis (t0 di narasiUcap -> R.narasiLatSum/N). Di akhir rekaman: log "Narasi: N kalimat dicampur, rata-rata jeda buat suara X detik, antrean terpanjang M, dipotong K".
- Uji: JVM TestNar2 (masuk=3, maxAntre=3, potong buang antrean -> senyap, narasi baru tetap bunyi). Harness 57/57. Lock round-trip 57/57.

## 3.37 (pengolah tetap dex 22, perubahan Lua saja)
- Narasi jadi seperti pembaca layar: membaca yang disentuh/disorot utuh, di jendela mana pun.
- narasiAmbilTeks: cari node bersorot aksesibilitas di jendela aktif dulu; kalau nil, pindai service.getWindows() (popup/menu/overlay). Hanya satu node punya a11y-focus global, jadi scan jendela hanya jalan saat fokus di luar jendela aktif.
- susunTeksNode: kumpulkan label dari node + seluruh anaknya (maks kedalaman 5, maks 24 anak/level), supaya nama kontak/grup WhatsApp ikut terbaca, bukan cuma "Foto profil". labelFotoSaja menyaring label foto (awalan foto/gambar/photo/image/avatar + "profile photo/picture") kalau ada teks lain. Buang pengulangan berurutan.
- Uji logika susun: testnode.lua (baris WhatsApp -> "nama, pesan, jam"; grup -> nama tanpa "Foto grup"; tombol utuh; cuma-foto tetap tampil). Harness 57/57, lock 57/57.

## 3.38 (pengolah dex 23)
- Tujuh efek suara cantik (untuk nasyid/vokal), semua default mati, level mati/ringan/sedang/kuat.
- Dex (Pengolah.java 3.21): kelas Cantik + BqVok (biquad, nama dibedakan dari Biquad lama), Comb & Allpass (Freeverb). Rantai: EQ vokal (HP 85Hz + peak 3.5kHz + highshelf 9kHz) -> kompresor (deteksi gabungan, atт5ms/rel150ms) -> kehangatan (tanh ternormalisasi) -> chorus (2 LFO, delay ~22ms) -> gaung (4 comb+2 allpass, feedback 0.76-0.86) -> gema (delay 120-250ms, feedback) -> pelebar stereo (mid/side). Dipanggil cantikFx.proses(y,ch) sesudah penguat, sebelum limiter; dibuat di siapkan() kalau ada yang menyala.
- Lua: setelan eqVok/kompVok/hangat/chorus/gaung/gema/lebar, seksi "Efek Suara Cantik" (Lanjutan), skenario "nasyidmerdu" (semua efek ringan + stereo), atur() di buatPengolah (mati/ringan/sedang/kuat->0-3), laporan status "EFEK SUARA CANTIK".
- Uji JVM TestFx: tiap efek lvl2 menghasilkan sinyal berhingga <33000, tak NaN, tak nol; pelebar stereo ok; ekor reverb meluruh ke senyap (stabil, tanpa runaway). Harness 57/57, lock 57/57.

## 3.39 (pengolah dex 24)
- Gaung diubah jadi hall sungguhan (sebelumnya terasa kamar mandi). Freeverb penuh: 8 comb + 4 allpass (dulu 4+2) untuk tail rapat/halus; pre-delay (15/25/35 ms) untuk kesan ruang luas; ukuran ruang membesar per tingkat (size 1.0/1.5/2.2 menskala delay comb+allpass); feedback 0.84/0.90/0.94 untuk ekor panjang; stereo spread (offset kanan) skala ukuran; fixedgain 0.015 ala Freeverb; gWet 0.3/0.42/0.55, gDry 0.9.
- Gema: feedback diredam one-pole (eDamp 0.3) supaya pantulan meredup tiap ulang, lebih alami.
- Lua: baris log tambahan "Efek cantik aktif: ..." tiap rekaman supaya mudah dianalisa. NOMOR_PENGOLAH_MIN=24.
- Uji JVM TestHall: ekor gaung memanjang per tingkat (lvl1 ekor~1s pendek, lvl3 masih ada di 4 dtk) — stabil, tanpa NaN, meluruh. Harness 57/57, lock 57/57.

## 3.40 (pengolah dex 25)
- Efek cantik jadi slider halus 0-100 persen (bukan lagi mati/ringan/sedang/kuat). Langkah bisa diatur: setelan "Langkah slider" 1/2/5/10 persen (standar 2).
- Dex (Pengolah.java 3.23): field efek jadi double 0..100; atur simpan apa adanya; siapkan kirim /100 ke Cantik; konstruktor Cantik pakai intensitas kontinu p=0..1 dan interpolasi semua parameter (EQ pres=p*5/air=p*4; komp thresh -12..-26/rasio1.5..5/makeup0..7; hangat drive1..3.5/mix0..0.55; chorus mix0..0.5/depth/rate; gaung room0.80..0.92/size1.0..2.4/wet0..0.6/predelay10..40ms; gema delay100..270ms/fb0..0.55/mix0..0.45; lebar 1..2).
- Lua: baris tampilan jenis "slider" (tombol s_<kunci> buka layar atur), aturSlider dengan tombol Naik/Turun + coba tangkap tombol volume lewat DialogInterface.OnKeyListener (createProxy, dibungkus pcall; kalau Jieshuo merebut volume, tombol layar tetap jalan), nilai diucapkan tiap ubah. buatPengolah kirim s.<efek> langsung (0-100). Skenario nasyidmerdu pakai persen (eq30 komp30 hangat25 chorus35 gaung40 lebar40). Laporan status & log "Efek cantik aktif" dalam persen.
- Uji JVM: 0% = efek mati tanpa crash; 34% vs 36% beda tipis (halus); semua efek 100% mono+stereo terbatas <=32767 tanpa NaN; gaung 100% = aula megah (RT60 ~6 dtk). Harness 57/57, lock 57/57.

## 3.41 (pengolah dex 26)
- Gaung & gema jadi kendali parameter TERPISAH (menyusul masukan: "panjang dan jeda tak terasa" dengan satu slider gabungan). Meniru alat reverb pro (acuan: Valhalla/Strymon, Q-SYS preset, SoundOnSound, UAudio; RT60 ruang: studio ~0,3s, aula ~1,7-2s, gereja/katedral 2-10s, Notre Dame ~6s; vokal: plat/room pendek, pre-delay 20-80ms, decay 0,8-1,8s, rendah dipotong).
- Dex (Pengolah.java 3.24): konstruktor Cantik kini terima double[] p (indeks P_*). GAUNG 8 param terpisah: gJumlah (wet 0..0.65), gJeda (pre-delay 5..80ms), gPanjang (room 0.70..0.96 = RT60, lepas dari ukuran), gUkuran (size 0.7..2.5), gGelap (damping 0.15..0.75), gRendah (potong rendah, one-pole HP 40..300Hz pada ekor), gRapat (difusi, allpass fb 0.40..0.75), gMod (modulasi: tunda-pecahan ber-LFO anti-logam). GEMA 5 param: eJumlah (mix), eJarak (delay 50..400ms), ePantul (fb 0..0.7), eCerah (one-pole 0.1 gelap..0.7 cerah), ePingpong (silang L/R, stereo). Lebar stereo tetap.
- Lua: 17 slider efek + preset, dibagi 3 submenu ("Efek: Preset dan Suara", "Efek: Gaung atau Ruang", "Efek: Gema atau Pantulan"). Picker "Preset efek" dengan 7 preset bernilai acuan: Mati, Vokal dekat (room pendek ~0,6s), Plat vokal (terang ~1,2s, difusi tinggi), Aula (~2s), Masjid Agung (katedral ~5s, gelap, +gema tipis), Panggung (~1,2s), Nasyid merdu (vokal+aula lembut+chorus). Mengatur slider manual -> preset jadi "sendiri" + olah nyala. Skenario nasyidmerdu ikut preset baru. NOMOR_PENGOLAH_MIN=26.
- Uji JVM TestMax: semua preset + MAKS(100) mono+stereo terbatas <1,1 tanpa NaN, ekor meluruh (tak meledak); gradien ekor sesuai nama (Masjid Agung paling panjang, Vokal dekat paling pendek). Harness 57/57, lock 57/57, inner terpublikasi 57/57.

## 3.42 (Paket 1, tanpa ubah dex)
- Setel ulang Gaya suara dengan acuan rekam suara pro: kajian jadi lebih jernih (jelas kuat, treble +2), nasyid dapat treble +2 dan desis ringan tapi dinamika tetap alami. ruangan & wawancara tetap.
- Skenario rekam kini jadi koordinator tunggal: satu pilih menyetel Gaya suara + Preset efek (lewat field "efek") + tangkapan sekaligus. Urutan terapan: GAYA dulu, lalu PRESET efek, lalu field skenario menimpa. Mengubah Gaya/Preset/slider efek -> skenario jadi "bebas".
- Skenario baru: ruangan, vokal (plat), aula, masjidagung, panggung, dan tiga skenario tempat ribut set-and-forget: pasar (air/kerumunan sedang, fokus dekat), bengkel (bising kuat + neural sedang + gerbang kuat untuk ledakan mesin), jalanraya (potong rendah/dengung kuat untuk angin+gemuruh). Acuan: SoundOnSound/SoundDevices (potong rendah buang bising frekuensi rendah), Elgato (matikan AGC saat berangin).
- Uji: harness 57/57, lock 57/57, inner terpublikasi 57/57.

## 3.43 (Paket 2, tanpa ubah dex)
- Temuan: fitur keandalan & anti-pecah yang diminta SUDAH ADA (peringatan suara keras/pelan, berhenti aman saat memori <150MB, batas ukuran WAV ~3,9GB, deteksi mik bisu 3 detik). Perekam sudah setara standar tinggi di sisi ini.
- Tambahan baru yang aman: verdikt tingkat level suara yang diucapkan setelah "Coba mikrofon" (sangat pelan/pelan/bagus/kuat aman/terlalu keras), sebagai alat ukur level ramah tunanetra sebelum merekam, tanpa mengganggu rekaman asli. R.tesMax dilacak selama tes.
- Uji: harness 57/57, lock 57/57, inner terpublikasi 57/57.
- DITUNDA (Paket 3, perlu uji di HP): pra-rekam, perekaman aktif-suara (VOX), 24-bit, penanda, rekam cadangan dua tingkat. Semua mengubah mesin rekam langsung -> dibangun satu per satu dengan uji HP, bukan diborong.

## 3.44 (perbaikan Pembersih)
- Keluhan Joni+teman: file yang sudah bagus jadi rusak setelah dibersihkan (Pembersih/Rapikan). Diagnosis: Pembersih selalu menerapkan EQ kejelasan "mik jepit" (rapiJelas default "sedang" -> jelas=1: -6dB@280, +4dB@3200, highshelf -4dB@6500). Hampir tak ada yang pakai mik jepit (hanya Joni punya, tak dipakai lama), jadi EQ itu mewarnai rekaman mik HP yang sudah bersih -> terdengar rusak. Saat rekaman berisik, manfaat buang bising menutupi warna EQ; saat sudah bersih, tinggal warnanya -> "biasanya bagus, sekarang rusak". Kode PembersihDalam sendiri TIDAK diubah (bukan bug baru).
- Perbaikan: rapiJelas default jadi "mati". Label diperjelas ("untuk mik HP" / "hanya kalau pakai mik jepit"). Migrasi sekali (migJelas): pengguna lama yang sudah menyimpan rapiJelas="sedang" otomatis dipaksa "mati" satu kali saat muat setelan, lalu disimpan; bisa dinyalakan lagi manual bila benar pakai mik jepit.
- Belum disentuh: Tes bandingkan & kalibrasi belum mencatat setelan aktif ke log (ditunda, akan ditambah).
- Uji: harness 57/57, lock 57/57, inner 57/57.

## 3.45 (pengolah dex 27)
- Gaung LEBAR STEREO (gLebar, param ke-19 P_GLEBAR): M/S widening pada ekor wet saja, suara kering tetap di tengah, aman mono (sum = mid). Rentang side 1..2.3x. Slider di akhir bagian Gaung. Preset: vokaldekat 20, platvokal 25, aula 40, masjidagung 45, panggung 35, nasyidmerdu 35. Acuan: SoundOnSound (Mid/Side, jangan maksimal), iZotope Nectar (Width 0-100%). Pingpong gaung TIDAK ditambah (survei: pingpong itu efek delay, sudah ada di gema).
- eqVok lengkap kurva vokal standar: tambah pemotong mud peaking 300Hz Q1.2 gain -pEq*4 (sebelum presence). Jadi: potong gemuruh 85Hz, potong mud 300Hz, presence 3.5kHz, udara 9kHz. Acuan: iZotope/Orphiq/audio.com vocal EQ chart.
- Uji JVM TestMax 12/12 (termasuk lebar 100% & masjidagung+lebar): terbatas <1,1, tanpa NaN, ekor meluruh, mono aman. Harness 57/57, lock 57/57, inner 57/57.
- PANDUAN diperbarui ke 23 bagian (dari 20): tambah "Efek suara cantik", "Membersihkan dan merapikan", "Patokan setelan"; Skenario rekam diperluas (koordinasi + tempat ribut); Tes bandingkan sebut verdikt level. uji.lua assertion 20->23.
