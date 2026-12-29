# Penempatan StrFast 2.0

Gunakan untuk portal baru dengan kolom vertikal persegi panjang dan balok horizontal yang berakhir rata di dua muka kolom sejajar. Modul Ruby mandiri, tanpa pemasangan gem tambahan. Serasa Core membaca atribut sesudah sinkronisasi. Tanpa Core, keluarkan usulan dan daftar elemen lokal serta sebutkan bahwa verifikasi OS belum berjalan.

## Ukur sebelum memilih kandidat

1. Baca revisi proyek, as, lantai, potongan, denah dan profil dunia setelah transformasi semua induk. Bandingkan irisan di kaki, ambang, kepala kusen dan bawah balok. Jangan menganggap satu kotak batas sebagai inti dinding. Ambil irisan bersama yang tersedia sepanjang tinggi elemen. Kurangi lapisan akhir tiap sisi sesuai detail. Untuk kolom ekspos gunakan batas ekspos yang disetujui.
2. Tentukan titik tumpu dari grid, pertemuan dinding permanen dan jalur beban. Pastikan dukungan di bawahnya diketahui. Jika posisi tumpuan tetap, kunci as. Periksa area pintu terbuka, fasad, railing, parkir, ruang gerak, bawah tangga, tinggi bersih dan reservasi MEP termasuk isolasi. Lubang kosong tidak selalu punya objek di model.
3. Petakan selubung dan penghalang ke [contoh manifest](frame.json). Angka contoh hanya data uji. Untuk bentuk L, berlubang atau melengkung, pecah penghalang menjadi prisma cembung yang menutup seluruh area berisiko. Gunakan satu selubung cembung yang aman per elemen. Jika perlu lintas selubung, detail transfer, sambungan miring, kantilever, balok menerus di atas kolom atau balok anak bertemu balok induk, periksa profil dan tumpuan secara khusus dengan [daftar koordinasi](coordination.md). Jangan menghapus batas agar lolos.

## Input v2

Semua koordinat lokal dalam mm. Sumbu sejajar dunia. `origin` adalah translasi ke dunia, juga mm. Arah positif sudut berlawanan jarum jam dari +X dalam derajat. Pertahankan ID, kode dan rujukan sumber pada revisi.

| Kunci | Isi |
|---|---|
| `hosts` | Zona diizinkan. Tiap objek berisi `id`, poligon XY cembung berurutan tanpa titik tutup atau titik segaris, dan `z` dari bawah ke atas. Seluruh penampang harus masuk. |
| `avoid` | Prisma terlarang dengan format sama. `gap` opsional dalam mm menambah jarak bebas di sumbu pemisah XY dan vertikal. Pada host, gap mengurangi ruang di semua sisi termasuk atas dan bawah. Nilai bawaan 0 mengizinkan persentuhan. Gunakan profil bersih eksplisit untuk toleransi asimetris. |
| Semua anggota | `id`, `host`, `source`, `level`, `ruang`, `tipe` dari katalog. `kode` bawaan sama dengan ID. `basis` bawaan skematik. Atribut OS pada grup daun memakai disiplin STR dan fase baru. Tipe standar empat digit seperti K-2030 dan B-1540 dicocokkan dengan ukuran cm. Cek tipe khusus dan pola DED terhadap katalog proyek. |
| `columns` | `size` sepanjang arah `angle` dan tegak lurusnya, `z`, `center` XY. `slide` adalah interval geser bertanda sepanjang arah itu. Tanpa slide posisi terkunci. Kolom atas menggunakan `below` berisi ID kolom bawah yang sudah terdaftar, tanpa center atau slide. Kedua elevasi harus bertemu dan as ikut bergerak bersama. |
| `beams` | `supports` dua ID kolom, `width`, `depth`, `tops` daftar elevasi muka atas sesuai prioritas. `angle` 0 untuk X dan 90 untuk Y. `slide` tegak lurus ke kiri dari arah balok relatif terhadap rata-rata as kedua tumpuan. Bawaan [0,0]. Kedua muka ujung harus tertampung penuh. Panjang bersih berbeda dari bentang as ke as untuk studi dimensi. |

Mesin mencoba as awal, batas gerak dan titik singgung hasil proyeksi sisi kedua profil. Ia meninjau juga penghalang tingkat atas, mencoba pergeseran kecil dahulu, lalu mundur ke pilihan sebelumnya bila anggota berikutnya gagal. Hasil pertama memenuhi batas input, tanpa jaminan optimum global. Pencarian dibatasi 50.000 kandidat dan 250 anggota per manifest. Bagi zona besar menurut jalur tumpuan dan sertakan batas tetangganya saat memeriksa. Periksa kembali semua pertemuan lintas zona.

## Pemeriksaan dan pembuatan

Jalankan dari folder skill dengan Ruby atau panggil fungsi yang sama di SketchUp. Contoh harus menghasilkan pergeseran kolom pertama −35 mm, balok pada Z 2800–3200 mm dan jarak muka 3835 mm.

```sh
ruby scripts/strfast_sketchup.rb references/frame.json
ruby scripts/strfast_sketchup.rb portal.json --viewport ars/elemen.json
```

Untuk OS, simpan salinan hasil awal `_serasa/viewport/elemen.json` sebagai masukan tetap. Pilih `"protect_classes":["kusen","tangga","plumbing","listrik"]` dan/atau `"protect":["kode-objek"]` di manifest. Hanya kelas dan kode yang disebut yang diimpor. Data kotak dunia dalam cm dikonversi ke mm lokal. Cek `checked_against` dan `classes_without_matches` terhadap daftar sumber. Beri kode pada objek yang belum terbaca atau ukur manual. Batas impor bersifat konservatif, dibulatkan oleh Core. Tambahkan toleransi dan ruang bebas sebagai profil manual di `avoid`. Jika kotak meliputi ruang kosong, ganti pilihan itu dengan profil terukur yang lebih tepat dan simpan alasannya. Jangan anggap penghalang yang tidak tercantum telah diuji.

Tinjau `placement`, potongan dan perubahan as. Periksa ulang posisi terhadap fondasi dan elevasi pelat. Setelah memverifikasi salinan kerja dan keluar dari konteks edit, gunakan hasil `revision` yang sudah diperiksa. Bila memakai Ruby SketchUp, muat skrip dari folder asli agar kedua file pendamping terbaca.

```ruby
load '/path/serasa-strfast/scripts/strfast_sketchup.rb'
peta = '/path/portal.json'
ars = '/path/ars/elemen.json' # nil bila tanpa impor
puts SerasaStrFast.check(peta, viewport: ars)
# Sesudah meninjau hasil, masukkan revision hasil check
SerasaStrFast.build(peta, viewport: ars, checked_revision: 'revision-yang-ditinjau',
                    expected_model_path: '/path/salinan.skp')
```

Adapter tidak menyimpan model atau menjalankan sync. Satu build mencakup seluruh grup StrFast yang dikelolanya per proyek. Jangan menimpa grup berisi pekerjaan lain. Untuk perubahan parsial, jalankan check lalu terapkan hanya selisihnya pada subgrup terkait lewat tool model. Periksa atribut grup daun, pertahankan sistem lain dan gunakan [prosedur revisi](sketchup-batch.md) untuk penggantian penuh. Jangan mengganti grup v1 campuran dengan satu portal v2.

## Sesudah model dibuat

1. Periksa [geometri fisik](coordination.md). Telusuri kontak kedua ujung balok pada potongan dan sisi sebaliknya, tumpuan kaki kolom, tinggi bersih, solid dan duplikasi. Cek cakupan QA lintas ARS, STR dan MEP, termasuk bagian tersembunyi dan pasangan yang terlewat. Periksa geometri nyata walau mesin analisis menggabungkan simpul terdekat.
2. Dalam proyek OS yang telah dikonfigurasi, pakai `Serasa.sync(push: false, model3d: true)` hanya pada tujuan kerja yang terverifikasi. Sync juga memperbarui data proyek. Ikuti alur kolaborasi OS, aktifkan ekspor per elemen di proyek dan jalankan `paket.py`. Tanpa izin publikasi jangan kirim Sheet atau terbitkan dashboard.
3. Jalankan audit di bawah. Hapus opsi viewport bila tanpa impor. Batas selisih kotak 0,5 mm mengikuti pembulatan Core. Untuk portal serong, pemeriksaan profil lokal tetap berlaku, tetapi pembaca beton OS mengasumsikan X/Y sehingga audit menahan jalur otomatis.
4. Dengan bahan, lokasi, beban, pondasi dan pola tipe yang sudah diperiksa, jalankan `rangka_beton.py` dari OS lalu audit lagi memakai `--frame`. Audit memeriksa sidik data, kehadiran batang dan sambungan antar-ID. Lanjutkan analisis dan pemeriksaan independen sesuai tahapan OS. Perubahan penampang atau posisi memerlukan pemeriksaan ulang, sync dan analisis baru.

```sh
ruby scripts/strfast_sketchup.rb portal.json --viewport ars/elemen.json --audit _serasa/viewport/elemen.json
ruby scripts/strfast_sketchup.rb portal.json --viewport ars/elemen.json --audit _serasa/viewport/elemen.json --frame _serasa/struktur.json
```

Pisahkan status geometri, cakupan input, sinkronisasi, sambungan dan hitungan. Jangan menyatakan struktur siap konstruksi berdasarkan hasil skrip ini.
