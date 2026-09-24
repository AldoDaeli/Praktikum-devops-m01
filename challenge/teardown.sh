#!/usr/bin/env bash
# teardown.sh - Menghentikan aplikasi dan membersihkan .venv secara aman.
#
# Pengaman:
#   - Path dihitung dari lokasi skrip, bukan dari input pengguna.
#   - Sebelum rm -rf, path divalidasi: tidak kosong, bukan symlink, benar-benar
#     bernama ".venv" di dalam direktori proyek, dan berisi pyvenv.cfg.
#   - PID hanya dimatikan bila proses tersebut memang menjalankan src/app.py.
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
VENV_DIR="$APP_DIR/.venv"
PID_FILE="$APP_DIR/.setup.pid"

die() {
  echo "GAGAL: $*" >&2
  exit 1
}

stop_app() {
  if [ ! -f "$PID_FILE" ]; then
    echo "[1/2] Tidak ada PID file, aplikasi dianggap tidak berjalan."
    return 0
  fi

  local pid
  pid="$(cat "$PID_FILE")"
  if ! [[ "$pid" =~ ^[0-9]+$ ]] || ((pid < 2)); then
    echo "  PID file berisi nilai tidak valid, dihapus."
    rm -f -- "$PID_FILE"
    return 0
  fi

  if ! kill -0 "$pid" 2>/dev/null; then
    echo "[1/2] Proses $pid sudah tidak ada."
    rm -f -- "$PID_FILE"
    return 0
  fi

  # Pastikan PID tersebut benar-benar aplikasi kita (PID bisa didaur ulang OS).
  local cmdline
  cmdline="$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null || true)"
  if [[ "$cmdline" != *"$APP_DIR/src/app.py"* ]]; then
    echo "  Proses $pid bukan aplikasi ini, TIDAK dihentikan. PID file dihapus."
    rm -f -- "$PID_FILE"
    return 0
  fi

  echo "[1/2] Menghentikan aplikasi (PID $pid)..."
  kill "$pid" 2>/dev/null || true
  local i
  for ((i = 0; i < 10; i++)); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
  done
  if kill -0 "$pid" 2>/dev/null; then
    echo "  Masih hidup, mengirim SIGKILL."
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f -- "$PID_FILE"
}

remove_venv() {
  echo "[2/2] Membersihkan virtual environment..."

  [ -n "$APP_DIR" ] || die "APP_DIR kosong."
  [ -n "$VENV_DIR" ] || die "VENV_DIR kosong."

  if [ ! -e "$VENV_DIR" ] && [ ! -L "$VENV_DIR" ]; then
    echo "  .venv tidak ada, tidak ada yang dihapus."
    return 0
  fi

  [ ! -L "$VENV_DIR" ] || die ".venv adalah symlink, penghapusan dibatalkan."
  [ -d "$VENV_DIR" ] || die ".venv bukan direktori."

  local real
  real="$(cd "$VENV_DIR" && pwd -P)"
  [ "$real" = "$APP_DIR/.venv" ] || die "path .venv tidak sesuai ($real)."
  [ -f "$real/pyvenv.cfg" ] || die "$real tidak tampak seperti virtual environment."

  rm -rf -- "$real"
  echo "  Dihapus: $real"
}

stop_app
remove_venv
echo "SELESAI: teardown berhasil."
