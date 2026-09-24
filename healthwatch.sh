#!/usr/bin/env bash
# Skrip pemantau kesehatan aplikasi web
set -euo pipefail
# Nilai awal pengaturan
JEDA=5
ALAMAT="http://127.0.0.1:5000/health"
BERKAS_LOG="healthwatch.log"
# Penghitung sesi
jml_cek=0
jml_insiden=0
jml_padam=0
kondisi_lama="UP"
mulai_padam=0
pernah_insiden=0
mulai_sesi=0
usage() {
  echo "Penggunaan:"
  echo "  $0 [--interval N] [--url URL]"
  echo
  echo "Pilihan:"
  echo "  --interval N   Jeda pemeriksaan dalam detik (default: 5)"
  echo "  --url URL      Alamat endpoint health check"
  echo "                 (default: http://127.0.0.1:5000/health)"
  echo "  -h, --help     Tampilkan bantuan"
}

gagal() {
  echo "ERROR: $*" >&2
  exit 1
}

validasi_interval() {
  [[ "$JEDA" =~ ^[1-9][0-9]*$ ]] ||
    gagal "interval harus berupa bilangan bulat positif"

  (( JEDA <= 3600 )) ||
    gagal "interval maksimal 3600 detik"
}

validasi_url() {
  [[ "$ALAMAT" =~ ^https?://[^[:space:]]+$ ]] ||
    gagal "URL harus diawali http:// atau https:// dan tidak boleh mengandung spasi"
}

waktu_ms() {
  date +%s%3N
}

waktu_iso() {
  date '+%Y-%m-%dT%H:%M:%S%z'
}

cetak_ringkasan() {
  local waktu_sekarang
  local total_waktu
  local persen

  waktu_sekarang=$(waktu_ms)

  # Jika program dihentikan ketika masih DOWN,
  # hitung waktu padam sampai Ctrl+C ditekan.
  if [[ "$kondisi_lama" == "DOWN" ]]; then
    jml_padam=$((jml_padam + (waktu_sekarang - mulai_padam) / 1000))
  fi

  total_waktu=$((waktu_sekarang - mulai_sesi))

  if (( total_waktu > 0 )); then
    persen=$(awk -v total="$total_waktu" \
      -v padam="$((jml_padam * 1000))" \
      'BEGIN { printf "%.2f", (1 - padam / total) * 100 }')
  else
    persen="100.00"
  fi

  echo
  echo "=== Ringkasan Pemantauan ==="
  echo "Jumlah cek      : $jml_cek"
  echo "Jumlah insiden  : $jml_insiden"
  echo "Total padam     : ${jml_padam} detik"
  echo "Ketersediaan    : ${persen}%"

  if [[ "$pernah_insiden" -eq 1 ]]; then
    exit 2
  fi

  exit 0
}

trap 'cetak_ringkasan' INT

# Membaca argumen
while (( $# > 0 )); do
  case "$1" in
    --interval)
      (( $# >= 2 )) || gagal "--interval membutuhkan nilai"
      JEDA="$2"
      shift 2
      ;;
    --url)
      (( $# >= 2 )) || gagal "--url membutuhkan URL"
      ALAMAT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      gagal "argumen tidak dikenal: $1"
      ;;
  esac
done

# Validasi seluruh pengaturan
validasi_interval
validasi_url

# Mulai sesi
mulai_sesi=$(waktu_ms)

# Kosongkan log lama agar hanya berisi sesi sekarang
: > "$BERKAS_LOG"

echo "Mulai memantau $ALAMAT setiap ${JEDA} detik."
echo "Log: $BERKAS_LOG"
echo "Tekan Ctrl+C untuk berhenti."

while true; do
  cap_waktu=$(waktu_iso)
  awal=$(waktu_ms)

  if curl -fsS --max-time "$JEDA" \
    -o /dev/null "$ALAMAT"; then
    kondisi="UP"
  else
    kondisi="DOWN"
  fi

  akhir=$(waktu_ms)
  respon=$((akhir - awal))

  # Informasi tambahan untuk transisi status
  tambahan=""

  # UP -> DOWN
  if [[ "$kondisi" == "DOWN" && "$kondisi_lama" == "UP" ]]; then
    mulai_padam=$(waktu_ms)
    jml_insiden=$((jml_insiden + 1))
    pernah_insiden=1

    tambahan=" incident_start=$cap_waktu"

    echo "$cap_waktu [MATI] Layanan tidak merespons!"
  fi

  # DOWN -> UP
  if [[ "$kondisi" == "UP" && "$kondisi_lama" == "DOWN" ]]; then
    selesai_padam=$(waktu_ms)
    mttr=$((selesai_padam - mulai_padam))
    jml_padam=$((jml_padam + mttr / 1000))

    tambahan=" mttr_ms=$mttr"

    echo "$cap_waktu [PULIH] Layanan kembali normal, MTTR: ${mttr} ms"
  fi

  # Satu baris log untuk setiap pemeriksaan
  echo "$cap_waktu status=$kondisi response_ms=$respon$tambahan" |
    tee -a "$BERKAS_LOG"

  jml_cek=$((jml_cek + 1))
  kondisi_lama="$kondisi"

  sleep "$JEDA"
done
