# perekam-sumber (PRIVAT)

Kode asli perekam suara Jieshuo. JANGAN pernah menaruh kode asli ke repo publik.

- src/perekam.lua : kode asli (induk).
- tools/kunci.lua : mesin pengunci (acak teks + sandi + VM + dua lapis + penangkal debugger).
- tools/lock_cli.lua : pengunci baris perintah.

Alur: sunting src/perekam.lua -> kunci -> terbitkan hasil terkunci ke
repo publik marjonicaniago-png/pengolah-suara-jieshuo (plugin/main.lua + versi_plugin.txt).
