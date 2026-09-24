#!/usr/bin/env bash
# setup.sh - Otomasi penyiapan & verifikasi aplikasi (The First Way: Flow)
# Versi challenge "Zero-Touch Verification".
#
# Pemakaian:
#   ./setup.sh           Siapkan lingkungan, jalankan aplikasi, lakukan smoke test
#   ./setup.sh --check   Hanya validasi prasyarat (tidak menjalankan aplikasi)
#   PORT=8000 ./setup.sh Mulai pencarian port dari 8000
#
# Keputusan desain untuk --check:
#   Port bentrok BUKAN kegagalan selama masih ada port bebas berikutnya.
#   exit 0 = siap (port yang akan dipakai dilaporkan)
#   exit 1 = Python/pip/venv/curl bermasalah, atau tidak ada port bebas.
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="$APP_DIR/.venv"
PID_FILE="$APP_DIR/.setup.pid"
START_PORT="${PORT:-5000}"
MAX_PORT_TRIES=20
HEALTH_RETRIES=5
HEALTH_DELAY=2
CHECK_ONLY=0
APP_PID=""

usage() {
  echo "Pemakaian: ./setup.sh [--check | -h | --help]"
}

case "${1:-}" in
  "") ;;
  --check) CHECK_ONLY=1 ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    echo "Argumen tidak dikenal: $1" >&2
    usage >&2
    exit 2
    ;;
esac

# ---------------------------------------------------------------------------
# Fungsi bantu
# ---------------------------------------------------------------------------
ok() { echo "  [OK]    $*"; }
bad() { echo "  [GAGAL] $*"; }

# Mengembalikan 0 jika port bebas di 127.0.0.1 (pakai socket Python, portabel).
port_is_free() {
  python3 - "$1" <<'PY'
import socket, sys
port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
try:
    s.bind(("127.0.0.1", port))
except OSError:
    sys.exit(1)
finally:
    s.close()
PY
}

# Mencetak port bebas pertama mulai dari START_PORT (maks MAX_PORT_TRIES port).
# Pesan informasi dikirim ke stderr supaya stdout hanya berisi nomor port.
find_free_port() {
  local port="$START_PORT"
  local i
  for ((i = 0; i < MAX_PORT_TRIES; i++)); do
    if ((port > 65535)); then
      break
    fi
    if port_is_free "$port"; then
      echo "$port"
      return 0
    fi
    echo "  [INFO]  Port $port sudah terpakai, mencoba $((port + 1))..." >&2
    port=$((port + 1))
  done
  return 1
}

# Memeriksa seluruh prasyarat; melaporkan semua masalah sekaligus.
# Mengembalikan 0 jika semua lolos, 1 jika ada yang gagal.
check_prereqs() {
  local failed=0

  if command -v python3 >/dev/null 2>&1; then
    ok "python3 ditemukan ($(python3 --version 2>&1))"
    if python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3,10) else 1)'; then
      ok "versi Python >= 3.10"
    else
      bad "dibutuhkan Python 3.10 atau lebih baru."
      failed=1
    fi
    if python3 -m pip --version >/dev/null 2>&1; then
      ok "pip tersedia"
    else
      bad "pip tidak ditemukan (sudo apt install python3-pip)."
      failed=1
    fi
    if python3 -c 'import venv, ensurepip' >/dev/null 2>&1; then
      ok "modul venv tersedia"
    else
      bad "modul venv tidak ditemukan (sudo apt install python3-venv)."
      failed=1
    fi
  else
    bad "python3 tidak ditemukan."
    failed=1
  fi

  if command -v curl >/dev/null 2>&1; then
    ok "curl tersedia"
  else
    bad "curl tidak ditemukan (dibutuhkan untuk health check)."
    failed=1
  fi

  return "$failed"
}

# Dipanggil saat skrip keluar (normal, error, Ctrl+C) agar tidak ada proses yatim.
cleanup() {
  if [ -n "$APP_PID" ]; then
    kill "$APP_PID" 2>/dev/null || true
    rm -f -- "$PID_FILE"
  fi
}

# ---------------------------------------------------------------------------
# Validasi input PORT
# ---------------------------------------------------------------------------
if ! [[ "$START_PORT" =~ ^[0-9]+$ ]] || ((START_PORT < 1024 || START_PORT > 65535)); then
  echo "GAGAL: PORT harus berupa angka 1024-65535 (diberikan: '$START_PORT')." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Tahap 1: prasyarat + port
# ---------------------------------------------------------------------------
echo "[1/5] Memeriksa prasyarat..."
if ! check_prereqs; then
  echo "GAGAL: prasyarat belum terpenuhi."
  exit 1
fi

if ! SELECTED_PORT="$(find_free_port)"; then
  bad "tidak ada port bebas sejak $START_PORT (dicoba $MAX_PORT_TRIES port)."
  exit 1
fi
if [ "$SELECTED_PORT" != "$START_PORT" ]; then
  echo "  [INFO]  Port $START_PORT bentrok, aplikasi akan memakai port $SELECTED_PORT."
else
  ok "port $SELECTED_PORT bebas"
fi

if [ "$CHECK_ONLY" -eq 1 ]; then
  echo "SIAP: lingkungan valid. Aplikasi akan berjalan di port $SELECTED_PORT."
  exit 0
fi

# Cegah dua instance sekaligus (PID file dipakai juga oleh teardown.sh).
if [ -f "$PID_FILE" ]; then
  OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [[ "$OLD_PID" =~ ^[0-9]+$ ]] && kill -0 "$OLD_PID" 2>/dev/null; then
    echo "GAGAL: aplikasi sudah berjalan (PID $OLD_PID). Jalankan ./teardown.sh dahulu." >&2
    exit 1
  fi
  rm -f -- "$PID_FILE"
fi

# ---------------------------------------------------------------------------
# Tahap 2-3: virtual environment + dependensi
# ---------------------------------------------------------------------------
echo "[2/5] Menyiapkan virtual environment..."
[ -d "$VENV_DIR" ] || python3 -m venv "$VENV_DIR"
# shellcheck source=/dev/null
source "$VENV_DIR/bin/activate"

echo "[3/5] Memasang dependensi terkunci..."
pip install --quiet --upgrade pip
pip install --quiet -r "$APP_DIR/requirements.txt"

# ---------------------------------------------------------------------------
# Tahap 4: jalankan aplikasi
# ---------------------------------------------------------------------------
echo "[4/5] Menjalankan aplikasi pada port $SELECTED_PORT..."
PORT="$SELECTED_PORT" python3 "$APP_DIR/src/app.py" &
APP_PID=$!
echo "$APP_PID" >"$PID_FILE"
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ---------------------------------------------------------------------------
# Tahap 5: smoke test dengan retry
# ---------------------------------------------------------------------------
echo "[5/5] Melakukan smoke test (maks $HEALTH_RETRIES percobaan, jeda ${HEALTH_DELAY}s)..."
healthy=0
for ((attempt = 1; attempt <= HEALTH_RETRIES; attempt++)); do
  # Jika proses aplikasi sudah mati, tidak ada gunanya mengulang. Ini juga
  # mencegah false positive bila layanan LAIN menjawab di port yang sama.
  if ! kill -0 "$APP_PID" 2>/dev/null; then
    echo "  Proses aplikasi berhenti sebelum sempat sehat."
    break
  fi
  if curl -fsS --max-time 2 "http://127.0.0.1:$SELECTED_PORT/health" >/dev/null 2>&1; then
    healthy=1
    break
  fi
  echo "  Percobaan $attempt/$HEALTH_RETRIES belum berhasil."
  if ((attempt < HEALTH_RETRIES)); then
    sleep "$HEALTH_DELAY"
  fi
done

if [ "$healthy" -ne 1 ]; then
  echo "GAGAL: aplikasi tidak merespons health check."
  exit 1
fi

echo "SUKSES: aplikasi berjalan dan lulus health check (PID $APP_PID, port $SELECTED_PORT)."
echo "Tekan Ctrl+C untuk menghentikan aplikasi."
wait "$APP_PID"
