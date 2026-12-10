# Secure Testing SODALIS

Dokumen ini menjelaskan pendekatan pengujian keamanan untuk SODALIS. Pengujian
ditujukan untuk membantu menemukan dan memperbaiki risiko pada aplikasi mobile,
dashboard admin, backend API, database Supabase, dan integrasi pembayaran.
Dokumen ini adalah panduan skenario; isinya bukan pernyataan bahwa semua
pengujian telah dijalankan atau bahwa sistem telah dinyatakan aman.

## Ruang Lingkup

SODALIS memiliki aplikasi mobile Flutter untuk borrower dan investor, dashboard
admin React/Vite, backend API Express, Supabase untuk autentikasi dan data, serta
integrasi layanan AI scoring dan pembayaran. Data yang perlu mendapat perhatian
khusus mencakup identitas pengguna, dokumen KYC, informasi rekening, pengajuan
pinjaman, investasi, dan status pembayaran.

Pengujian dilakukan hanya pada perangkat, akun, dan lingkungan yang dimiliki
atau telah mendapat izin untuk diuji. Gunakan data dummy dan kredensial sandbox;
jangan memindai layanan produksi tanpa izin tertulis.

## Metode Pengujian

### Black-box dan Dynamic Testing

Pengujian ini memeriksa perilaku aplikasi/API dari luar tanpa mengandalkan akses
ke source code.

| Tool | Penggunaan pada SODALIS |
|---|---|
| OWASP ZAP | DAST pada admin web dan API lokal/staging, termasuk pemeriksaan konfigurasi web serta temuan XSS atau header yang relevan. |
| HTTP Toolkit | Mengamati request dan response aplikasi mobile/API saat memakai akun uji; membantu memeriksa autentikasi, data yang dikirim, dan respons server. |
| MobSF Dynamic Analyzer | Mengamati perilaku aplikasi Android saat berjalan di emulator uji, jika dynamic analysis tersedia dan dikonfigurasi. |

OWASP ZAP dan HTTP Toolkit adalah alat pengujian dinamis/black-box. Hasil
pemindaian otomatis perlu ditinjau manual karena dapat menghasilkan false
positive atau tidak mencakup seluruh alur aplikasi.

### White-box dan Static Testing

Pengujian ini memeriksa source code atau konfigurasi internal untuk menilai
aturan, cabang logika, dan pembatasan akses.

| Alat/teknik | Penggunaan pada SODALIS |
|---|---|
| MobSF Static Analyzer | Memeriksa APK atau source mobile yang didukung, seperti manifest, permission, konfigurasi, dan komponen/dependensi yang dapat dianalisis. |
| Code review | Memeriksa implementasi Flutter/Dart, React/TypeScript, Express/JavaScript, SQL/RLS Supabase, serta konfigurasi integrasi. |

Pemindaian APK MobSF tidak selalu memeriksa seluruh logika bisnis Dart. Karena
itu, gunakan hasil MobSF sebagai salah satu masukan dan lengkapi dengan
pemeriksaan source code. Jika MobSF digunakan untuk dynamic analysis, kategorikan
pengujian tersebut sebagai pengujian dinamis, bukan white-box.

## Skenario Keamanan

| Area | Skenario | Hasil yang diharapkan |
|---|---|---|
| Autentikasi | Login admin dengan kredensial benar/salah; akses API dengan token tidak ada, tidak valid, atau kedaluwarsa | Login hanya berhasil untuk kredensial valid; endpoint admin menolak sesi yang tidak sah |
| Otorisasi dan RLS | Borrower atau investor mencoba membaca data milik akun uji lain; permintaan tanpa sesi | Pengguna hanya dapat mengakses data sesuai identitas dan perannya |
| Validasi input | Mengirim data pengajuan yang kosong atau di luar aturan bisnis | API menolak input dan tidak menyimpan perubahan yang tidak valid |
| Unggahan KYC | Mengunggah format yang tidak didukung atau ukuran yang melebihi batas; mencoba mengakses dokumen tanpa otorisasi | File yang tidak valid ditolak; dokumen tidak tersedia untuk pengguna yang tidak berwenang |
| Konfigurasi web/API | Menguji origin yang tidak masuk allowlist dan memeriksa respons error produksi | Origin yang tidak dipercaya ditolak; respons tidak membocorkan detail internal |
| Pembayaran/webhook | Mengirim notifikasi dengan tanda tangan tidak valid di lingkungan uji | Notifikasi ditolak dan status pinjaman/pembayaran tidak berubah |
| Rahasia aplikasi | Memeriksa konfigurasi dan artefak build untuk secret server-side | Service-role key, JWT secret, dan payment secret hanya berada di backend, tidak di APK atau bundle web |

Gunakan akun borrower, investor, dan admin uji yang terpisah. Untuk pengujian
akses, bandingkan akses akun pemilik data dengan akun lain; jangan memakai data
pengguna nyata.

## Alur Kerja yang Disarankan

1. Siapkan lingkungan lokal atau staging terisolasi, akun uji, dan data dummy.
   Pastikan konfigurasi memakai kredensial sandbox.
2. Jalankan MobSF Static Analyzer pada APK/build uji. Simpan versi aplikasi,
   konfigurasi pemindaian, dan hasilnya.
3. Jalankan mobile app dan backend uji. Gunakan HTTP Toolkit untuk mengamati
   alur API yang relevan; samarkan token dan data pribadi sebelum menyimpan bukti.
4. Jalankan OWASP ZAP terhadap target lokal/staging yang telah ditentukan.
   Batasi active scan hanya pada target yang diizinkan.
5. Tinjau setiap temuan secara manual, cocokkan dengan source/configuration,
   catat false positive, lakukan perbaikan, lalu uji ulang.

MobSF dapat dijalankan menggunakan konfigurasi Docker yang tersedia:

```sh
docker compose -f sodalis-security-audit/docker-compose.yml up -d mobsf
```

Dengan konfigurasi saat ini, antarmuka MobSF tersedia di
`http://localhost:8088`. Pastikan Docker berjalan sebelum menjalankan perintah.

## Area Prioritas dari Source Saat Ini

Hal-hal berikut perlu diverifikasi terhadap konfigurasi database dan deployment
yang benar-benar digunakan:

- `mobile/supabase/schema.sql` berisi beberapa policy RLS dengan kondisi
  `USING (true)` atau `WITH CHECK (true)`. Jika policy tersebut aktif, akses
  belum dibatasi berdasarkan pemilik data. Periksa seluruh policy aktif karena
  policy permissive yang tersisa dapat memperluas akses.
- `admin/backend/src/app.js` memiliki callback CORS yang menerima origin di luar
  daftar konfigurasi. CORS produksi seharusnya hanya mengizinkan origin yang
  benar-benar dipercaya.
- Folder unggahan disajikan melalui static path `/uploads`. Verifikasi bahwa
  dokumen KYC tidak dapat diakses publik tanpa otorisasi.
- Midtrans webhook memiliki aturan bypass signature untuk konfigurasi
  development. Pastikan bypass hanya aktif di development dan pengujian
  production-like menggunakan server key sandbox yang valid.

Temuan di source belum otomatis membuktikan konfigurasi production memiliki
perilaku yang sama. Catat apakah sebuah temuan berasal dari source, konfigurasi
staging, atau sistem yang benar-benar diuji.

## Pencatatan Hasil

Untuk setiap pengujian, catat:

- tanggal, versi/commit aplikasi, target, dan environment;
- nama serta versi tool, mode scan, dan konfigurasi penting;
- ID skenario, hasil aktual, hasil yang diharapkan, dan status;
- tingkat risiko, bukti yang sudah disamarkan, langkah perbaikan, dan hasil uji
  ulang.

Jangan menyimpan password, access token, service-role key, data KYC, atau data
rekening dalam laporan. Tidak adanya temuan dari tool otomatis bukan bukti bahwa
aplikasi bebas dari kerentanan.
