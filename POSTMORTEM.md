# Blameless Postmortem - Insiden Kegagalan Deployment Manual

## Ringkasan Insiden
Pada simulasi serah-terima aplikasi app-sentra dari peran Development ke
Operations, aplikasi tidak dapat langsung dijalankan di lingkungan Ops
menggunakan prosedur manual (HANDOVER.md). Fase Ops berlangsung 13 menit
dengan 3 kali percobaan gagal sebelum akhirnya berhasil. Bila dihitung dari
seluruh aliran nilai (penulisan kode hingga aplikasi terverifikasi), total
Lead Time end-to-end adalah 46 menit.

## Kronologi (timeline)
| Waktu | Kejadian |
|-------|----------|
| 11:08 | Ops menerima paket serah-terima (folder src/ dan HANDOVER.md) |
| 11:10 | Ops menjalankan aplikasi dan gagal (kegagalan 1). HANDOVER.md tidak menyebut hak eksekusi berkas maupun versi Python yang dibutuhkan |
| 11:15 | Ops mencoba memasang dependensi dan gagal (kegagalan 2). HANDOVER.md hanya berisi "Install dependensi" tanpa daftar paket, versi, atau virtual environment |
| 11:15 - 11:21 | Ops memperbaiki galat tanpa bisa bertanya ke Dev (kegagalan 3 terjadi pada rentang ini) |
| 11:21 | Aplikasi berhasil merespons curl. Insiden dinyatakan selesai dengan status Berhasil |

## Dampak (waktu terbuang, jumlah kegagalan)
- Lead Time manual fase Ops: 13 menit (11:08 - 11:21)
- Lead Time end-to-end (VSM): 46 menit, terdiri dari Σ PT 27,5 menit dan Σ WT 18,5 menit
- Jumlah kegagalan: 3 kali
- Wait Time terbesar ada pada serah-terima artefak: 16,5 dari 18,5 menit
  (sekitar 89% dari seluruh waktu tunggu)
- Flow Efficiency (JOB 3): 59,78% atau sekitar 40% waktu terbuang untuk menunggu
- Pertanyaan yang seharusnya diajukan ke Dev namun tertahan aturan: 4 pertanyaan
  1. Bagaimana mengatasi masalah hak eksekusi berkas?
  2. Bagaimana cara memasang dependensi?
  3. Versi Python berapa yang dibutuhkan?
  4. Dependensi apa saja yang harus dipasang?
- Aktivitas dengan %C/A terendah (0%): menulis kode, menulis dokumen
  serah-terima, dan serah-terima artefak. Serah-terima artefak menjadi titik
  paling kritis karena juga memiliki Wait Time terbesar.

## Akar Masalah pada SISTEM (bukan pada orang)
1. Tidak ada standar/template serah-terima, sehingga kelengkapan instruksi
   bergantung pada ingatan penulisnya.
2. Paket serah-terima tidak memiliki daftar dependensi (requirements.txt),
   dan tidak ada mekanisme yang memeriksa kelengkapan paket sebelum dikirim.
3. Lingkungan kerja tidak didefinisikan secara reproducible. Pada simulasi
   ini Dev dan Ops berbagi satu VM yang sama (hanya berbeda user), sehingga
   selisih versi tidak muncul. Kegagalan tetap terjadi karena tidak ada
   virtual environment dan dependensi tidak terdefinisi. Pada lingkungan nyata
   dengan mesin terpisah, dampaknya akan lebih besar.
4. Tidak ada verifikasi otomatis (smoke test) sebelum artefak diserahkan.
5. Alur komunikasi bersifat satu arah, sehingga ambiguitas tidak bisa
   diklarifikasi tepat waktu (4 pertanyaan tertahan, 16,5 menit menunggu
   pada tahap serah-terima).

## Tindakan Perbaikan (action items) + penanggung jawab peran
| No | Tindakan | Penanggung jawab | Status |
|----|----------|------------------|--------|
| 1 | Ganti instruksi manual dengan skrip setup.sh yang dapat dieksekusi | Dev | Selesai (JOB 4) |
| 2 | Kunci versi dependensi dalam requirements.txt dan sertakan di setiap rilis | Dev | Selesai (JOB 4) |
| 3 | Tambahkan pemeriksaan prasyarat + health check otomatis pada skrip | Dev | Selesai (JOB 4) |
| 4 | Verifikasi paket di lingkungan Ops sebelum dinyatakan siap serah-terima | Ops | Selesai (JOB 4) |
| 5 | Sepakati template serah-terima dan kanal komunikasi dua arah | Dev + Ops | Direncanakan |

## Pelajaran yang Diambil
- Kegagalan berulang pada proses manual menandakan cacat sistem, bukan
  kelalaian individu.
- Otomasi menurunkan Lead Time dari 46 menit menjadi 20 menit (hemat 26 menit
  atau sekitar 56,5%), jumlah langkah manual dari 6 menjadi 1, dan jumlah
  kegagalan dari 3 menjadi 0.
- Menggeser pengetahuan dari kepala orang ke skrip yang dapat dieksekusi
  membuat hasil konsisten meskipun personelnya berganti.
