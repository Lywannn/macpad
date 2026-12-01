# Uji penerimaan mode Sidecar

Dijalankan pada 2026-12-01 pukul 11.00–11.17 WIB, bersama pemilik di depan Mac dan iPad, setelah instalasi nyata (`scripts/install.sh --dock`). Build akhir: commit c6c78b2.

Cara kerja selama uji:

- Pemilik menjalankan uji 1–4 dari Dock dan keyboard; uji 5–6 dijalankan lewat CLI (`sidecar --confirm-seconds 0`).
- Status layar direkam dari proses terpisah (`ipadmode-spike list`) setiap 0,3 dtk, dan kejadian daemon dibaca dari `ipadmode.jsonl`.
- iPad Air (iPad13,16), Sidecar nirkabel (AWDL). Susunan baseline: Legion (id 1) main 3440x1440 di (0,0), P24 (id 3) potret 1080x1920 di (−1080,−326).

Tanda # merujuk ke tabel skenario kegagalan di spec §9.

| Langkah | Skenario | Hasil |
|---|---|---|
| Instalasi | `install.sh --dock` | ✅ `doctor` OK semua, termasuk "API Sidecar (SidecarCore) tersedia". Tombol **iPad Sidecar** ditambahkan ke Dock. |
| 1 | Klik iPad Sidecar, ketuk Pertahankan di iPad | ✅ Masuk dalam ±2 dtk: Sidecar jadi satu-satunya layar, main, 1373x954 HiDPI; kedua monitor offline. Dialog muncul dan bisa diketuk di iPad. |
| 2 | Klik Layar Normal (di Dock iPad) | ❌→✅ Percobaan pertama: monitor kembali, tapi iPad yang disambung lagi sebagai monitor ke-3 langsung ditutup agen ("The Sidecar virtual display is the last online display"), karena P24 masih berkedip bangun dari standby. **Diperbaiki (ebb15ef):** sambung ulang menunggu semua monitor menyala stabil 2 dtk (maks. 6 dtk), dicek 2 dtk kemudian, dan dicoba sekali lagi. Percobaan ulang: monitor menyala dalam ±1 dtk, iPad kembali sebagai monitor ke-3 ±6 dtk setelah klik dan tetap tersambung. |
| 3 | #19 kunci Mac (⌃⌘Q) saat mode aktif | ✅ Dimulai saat iPad sudah jadi monitor ke-3: sesi biasa diputus dulu, lalu sesi exclusive. Saat Mac terkunci: sesi diputus, monitor menyala dalam ±1 dtk dan menampilkan layar kunci; iPad tidak disambung lagi. |
| 4 | Hotkey ⌃⌥⌘N (Ctrl+Alt+Windows+N di keyboard PC) | ✅ Monitor menyala dalam ±1 dtk, iPad kembali sebagai monitor ke-3. |
| 5 | #4 daemon `kill -9` saat mode aktif | ❌→✅ Percobaan pertama: launchd menyalakan daemon lagi dalam <1 dtk dan rekonsiliasi memutus sesi; monitor kembali dalam ±1 dtk. Tapi ID layar Sidecar yang sudah hilang terbaca vendor/model 0xFFFFFFFF, dianggap monitor fisik, dicoba dinyalakan selama 10 dtk, dan memunculkan notifikasi salah "Monitor Display 101 belum menyala". **Diperbaiki (c6c78b2):** entri seperti itu dan placeholder `'unkn'` tidak dimasukkan ke daftar layar. Percobaan ulang bersih: pulih dalam ±1 dtk tanpa notifikasi salah. |
| 6 | #3 koneksi iPad putus (Wi-Fi Mac dimatikan) | ✅ Agen menyerah setelah ±9 dtk dan menyalakan monitor; daemon mencatat `guard.target.lost` dan kembali Normal. Setelah Wi-Fi menyala, iPad tidak disambung otomatis (sesuai desain v1). |
| Watchdog | Semua langkah di atas | ✅ Tidak ada entri baru di `watchdog.jsonl`. |

Catatan:

- Setelah iPad kembali sebagai monitor ke-3, P24 ada di (−1080,−288), bukan (−1080,−326). Sebelum iPad tersambung, P24 kembali tepat ke −326. Pergeseran ini tampaknya susunan yang diingat macOS untuk kombinasi tiga layar, bukan hasil kerja `ipadmode`.
- Mode HiDPI 1373x954 sudah aktif sejak awal di semua uji, karena macOS mengingat pilihan dari spike SP6 untuk layar Sidecar ini. Jadi langkah `sharpenSidecar` belum teruji di hardware; jalurnya sudah diuji dengan unit test.

Belum diuji:

- Mode kabel lewat `ipadmode` (transport kabel baru diuji di spike SP5/SP6).
- Mac tanpa monitor (dibawa bepergian), dan layar cadangan headless (bagian Rencana 2 berikutnya).
- Logout dan SP7 (cabut listrik).
