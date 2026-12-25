#!/usr/bin/env bash
# ==============================================================================
# lib/noxxz/commands.sh — Subcommand implementations for noxxz
# ==============================================================================

noxxz_hr() {
  printf '%s\n' "--------------------------------------------------"
}

# ── STATUS ────────────────────────────────────────────────────────────────────
cmd_status() {
  local uptime loadavg
  uptime=$(noxxz_get_uptime)
  loadavg=$(noxxz_get_loadavg)
  local ram_info disk_info
  read -r -a ram_info  <<< "$(noxxz_get_ram)"
  read -r -a disk_info <<< "$(noxxz_get_disk)"

  local ram_total="${ram_info[0]:-0}"
  local ram_used="${ram_info[1]:-0}"
  local ram_free="${ram_info[2]:-0}"
  local ram_avail="${ram_info[3]:-0}"
  local disk_size="${disk_info[0]:-N/A}"
  local disk_used="${disk_info[1]:-N/A}"
  local disk_avail="${disk_info[2]:-N/A}"
  local disk_pct="${disk_info[3]:-N/A}"

  noxxz_hr
  printf " NOXXXZ STATUS\n"
  noxxz_hr
  printf " Uptime       : %s\n" "$uptime"
  printf " Load Average : %s\n" "$loadavg"
  printf " RAM Usage    : %s MB / %s MB (Free: %s MB, Avail: %s MB)\n" \
    "$ram_used" "$ram_total" "$ram_free" "$ram_avail"
  printf " Storage      : %s / %s (%s) [Free: %s]\n" \
    "$disk_used" "$disk_size" "$disk_pct" "$disk_avail"
  noxxz_hr
  printf " SERVICE STATUS\n"
  noxxz_hr
  printf " %-22s : %s\n" "Web Panel (${NOXXX_PORT:-8080})" "$( noxxz_check_tcp 127.0.0.1 "${NOXXX_PORT:-8080}" && echo "OPEN" || echo "CLOSED" )"
  if [[ -n "${ROUTER_PORT:-}" ]]; then
    printf " %-22s : %s\n" "9Router (${ROUTER_PORT})"  "$( noxxz_check_tcp 127.0.0.1 "${ROUTER_PORT}" && echo "OPEN" || echo "CLOSED" )"
  fi

  local pm2_status
  pm2_status=$(noxxz_pm2_status 2>/dev/null)
  printf " %-22s : %s\n" "PM2 (${NOXXX_PM2_NAME:-noxxz})" "${pm2_status:-UNKNOWN}"

  local p
  for p in "${SSH_PORTS[@]:-8022 22}"; do
    printf " %-22s : %s\n" "SSH ($p)" "$( noxxz_check_tcp 127.0.0.1 "$p" && echo "OPEN" || echo "CLOSED" )"
  done
  noxxz_hr
}

# ── SSH ───────────────────────────────────────────────────────────────────────
cmd_ssh() {
  local host="${SSH_HOST:-127.0.0.1}"
  noxxz_hr
  printf " SSH PORT CHECK  (Host: %s)\n" "$host"
  noxxz_hr
  printf " %-8s  %-10s  %-20s\n" "PORT" "STATUS" "NOTE"
  printf " %-8s  %-10s  %-20s\n" "----" "------" "----"
  for p in "${SSH_PORTS[@]:-8022 22}"; do
    local note="Standard SSH"
    [[ "$p" == "8022" ]] && note="Termux Default SSH"
    local st; noxxz_check_tcp "$host" "$p" && st="OPEN" || st="CLOSED"
    printf " %-8s  %-10s  %-20s\n" "$p" "$st" "$note"
  done
  noxxz_hr
}

# ── ROUTER ────────────────────────────────────────────────────────────────────
cmd_router() {
  if [[ -z "${ROUTER_PORT:-}" ]]; then
    echo "[noxxz] 9Router tidak dikonfigurasi. Isi ROUTER_PORT di config/noxxz.conf untuk mengaktifkan."
    return 0
  fi
  local host="${ROUTER_HOST:-127.0.0.1}"
  local port="${ROUTER_PORT}"
  noxxz_hr
  printf " 9ROUTER GATEWAY CHECK\n"
  noxxz_hr
  printf " Target   : %s:%s\n" "$host" "$port"
  local result status lat detail
  result=$(noxxz_check_router "$host" "$port")
  read -r status lat detail <<< "$result"
  if [[ "$status" == "OPEN" ]]; then
    printf " Status   : OPEN\n"
    printf " Latency  : %s\n" "$lat"
    printf " Response : %s\n" "$detail"
  else
    printf " Status   : CLOSED / UNREACHABLE\n"
  fi
  noxxz_hr
}

# ── SERVICES ──────────────────────────────────────────────────────────────────
cmd_services() {
  noxxz_hr
  printf " SERVER SERVICES STATUS\n"
  noxxz_hr
  printf " %-24s  %-10s  %-12s\n" "SERVICE" "STATUS" "PID"
  printf " %-24s  %-10s  %-12s\n" "-------" "------" "---"
  for item in "${SERVICES[@]}"; do
    local name="${item%%:*}"
    local pattern="${item#*:}"
    local pids
    pids=$(noxxz_check_process "$pattern" | tr '\n' ',' | sed 's/,$//')
    if [[ -n "$pids" ]]; then
      local pid_short="$pids"
      [[ ${#pid_short} -gt 12 ]] && pid_short="${pid_short:0:9}..."
      printf " %-24s  %-10s  %-12s\n" "$name" "ACTIVE" "$pid_short"
    else
      printf " %-24s  %-10s  %-12s\n" "$name" "INACTIVE" "-"
    fi
  done
  noxxz_hr
}

# ── LOG ───────────────────────────────────────────────────────────────────────
cmd_log() {
  local target_file="${1:-}"
  local lines="${2:-${LOG_DEFAULT_LINES:-30}}"
  local log_dir="${LOG_DIR:-${NOXXX_ROOT}/data/logs}"

  local pm2_logs="${PM2_HOME:-$HOME/.pm2}/logs"
  local extra_logs=()
  [[ -d "$pm2_logs" ]] && extra_logs=( "$pm2_logs" )

  if [[ ! -d "$log_dir" && ${#extra_logs[@]} -eq 0 ]]; then
    echo "[noxxz] Direktori log tidak ditemukan: $log_dir"
    return 1
  fi

  local files=()
  if [[ -d "$log_dir" ]]; then
    while IFS= read -r f; do [[ -n "$f" ]] && files+=("$f"); done \
      < <(find "$log_dir" -maxdepth 2 -type f -name '*.log*' 2>/dev/null | sort)
  fi
  for edir in "${extra_logs[@]}"; do
    while IFS= read -r f; do [[ -n "$f" ]] && files+=("$f"); done \
      < <(find "$edir" -maxdepth 1 -type f -name '*.log' 2>/dev/null | sort)
  done

  if [[ -n "$target_file" ]]; then
    if [[ "$target_file" =~ ^[0-9]+$ ]] && (( target_file >= 1 && target_file <= ${#files[@]} )); then
      target_file="${files[$((target_file - 1))]}"
    elif [[ ! -f "$target_file" ]] && [[ -f "${log_dir}/${target_file}" ]]; then
      target_file="${log_dir}/${target_file}"
    fi
    noxxz_hr
    printf " LOG: %s  (Tail %s baris)\n" "$(basename "$target_file")" "$lines"
    noxxz_hr
    tail -n "$lines" "$target_file"
    noxxz_hr
    return 0
  fi

  if [[ ${#files[@]} -eq 0 ]]; then
    echo "[noxxz] Tidak ada file log ditemukan."
    return 0
  fi

  noxxz_hr
  printf " DAFTAR FILE LOG\n"
  noxxz_hr
  local i=1
  for f in "${files[@]}"; do
    local sz; sz=$(ls -lh "$f" 2>/dev/null | awk '{print $5}')
    printf " [%d] %-40s (%s)\n" "$i" "$f" "$sz"
    ((i++))
  done
  noxxz_hr

  if [[ -t 0 ]]; then
    printf "Pilih nomor log (1-%d, q=batal): " "${#files[@]}"
    local choice; read -r choice
    [[ "$choice" =~ ^[Qq]$ || -z "$choice" ]] && { echo "Dibatalkan."; return 0; }
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#files[@]} )); then
      local picked="${files[$((choice - 1))]}"
      printf "Jumlah baris [default %s]: " "$lines"
      local n; read -r n
      [[ -n "$n" && "$n" =~ ^[0-9]+$ ]] && lines="$n"
      printf "\n--- %s (Tail %s) ---\n" "$(basename "$picked")" "$lines"
      tail -n "$lines" "$picked"
    else
      echo "[noxxz] Pilihan tidak valid."
    fi
  else
    tail -n "$lines" "${files[0]}"
  fi
}

# ── PING ──────────────────────────────────────────────────────────────────────
cmd_ping() {
  local target="${1:-}"
  if [[ -z "$target" ]]; then
    if [[ -t 0 ]]; then
      printf "Host/IP target [default %s]: " "${PING_DEFAULT_HOST:-1.1.1.1}"
      read -r target
    fi
    target="${target:-${PING_DEFAULT_HOST:-1.1.1.1}}"
  fi
  noxxz_hr
  printf " PING TEST: %s  (3 paket, timeout 2s)\n" "$target"
  noxxz_hr
  ping -c 3 -W 2 "$target" 2>&1 || printf "[noxxz] Ping ke %s gagal.\n" "$target"
  noxxz_hr
}

# ── UPTIME ────────────────────────────────────────────────────────────────────
cmd_uptime() {
  noxxz_hr
  printf " UPTIME & WAKTU\n"
  noxxz_hr
  printf " Waktu Server : %s\n" "$(date '+%Y-%m-%d %H:%M:%S')"
  printf " Uptime       : %s\n" "$(noxxz_get_uptime)"
  noxxz_hr
}

# ── UPDATE ────────────────────────────────────────────────────────────────────
cmd_update() {
  noxxz_hr
  printf " UPDATE PACKAGES\n"
  noxxz_hr

  printf " [1] pkg update...\n"
  pkg update -y 2>&1 | tail -3

  printf "\n [2] pkg upgrade...\n"
  pkg upgrade -y 2>&1 | tail -5

  local router_dir
  router_dir="$(npm root -g 2>/dev/null)/9router"
  if [[ -d "$router_dir" ]]; then
    noxxz_hr
    printf " UPDATE 9ROUTER ke versi latest\n"
    noxxz_hr
    local current_ver latest_ver
    current_ver=$(grep -m1 '"version"' "$router_dir/package.json" 2>/dev/null | grep -o '[0-9][0-9.]*' | head -1)
    printf " Versi saat ini : %s\n" "${current_ver:-unknown}"
    latest_ver=$(npm view 9router version 2>/dev/null | tail -1)
    printf " Versi terbaru  : %s\n" "${latest_ver:-unknown}"
    if [[ "$current_ver" == "$latest_ver" && -n "$current_ver" ]]; then
      printf " 9Router sudah versi terbaru. Tidak perlu update.\n"
    else
      printf " Mengupdate 9router via npm...\n"
      npm install -g 9router@latest 2>&1 | tail -5
      printf " Selesai. Restart 9Router agar versi baru aktif.\n"
    fi
  fi

  noxxz_hr
  printf " Semua update selesai.\n"
  noxxz_hr
}

# ── RESTART ───────────────────────────────────────────────────────────────────
cmd_restart() {
  noxxz_hr
  printf " RESTART SERVER  (via pm2)\n"
  noxxz_hr
  printf " Menjalankan: pm2 restart %s\n\n" "${NOXXX_PM2_NAME:-noxxz}"
  noxxz_pm2 restart "${NOXXX_PM2_NAME:-noxxz}" 2>&1
  noxxz_hr
  printf " Server sedang di-restart. Cek status dengan 'noxxz status'.\n"
  noxxz_hr
}

# ── STOP ──────────────────────────────────────────────────────────────────────
cmd_stop() {
  noxxz_hr
  printf " STOP SERVER  (via pm2)\n"
  noxxz_hr
  printf " Menjalankan: pm2 stop %s\n\n" "${NOXXX_PM2_NAME:-noxxz}"
  noxxz_pm2 stop "${NOXXX_PM2_NAME:-noxxz}" 2>&1
  noxxz_hr
  printf " Server dihentikan. Jalankan 'noxxz restart' untuk menghidupkan kembali.\n"
  noxxz_hr
}

# ── LOGS (live) ───────────────────────────────────────────────────────────────
cmd_logs() {
  local target="${1:-${NOXXX_PM2_NAME:-noxxz}}"
  noxxz_hr
  printf " LIVE LOGS PM2  (app: %s)  Ctrl+C untuk berhenti\n" "$target"
  noxxz_hr
  noxxz_pm2 logs "$target" --raw --lines 50 2>&1
}

# ── REPORT ────────────────────────────────────────────────────────────────────
cmd_report() {
  local ts; ts=$(date +%Y%m%d-%H%M%S)
  local report_dir="${NOXXX_ROOT}/backups/report-${ts}"
  local dl_dir="${HOME}/storage/downloads"
  [[ -d "$dl_dir" ]] || dl_dir="${NOXXX_ROOT}/backups"

  noxxz_hr
  printf " MEMBUAT REPORT DIAGNOSA\n"
  noxxz_hr

  mkdir -p "$report_dir"

  {
    printf "Generated : %s\n" "$(date)"
    printf "Uptime    : %s\n" "$(noxxz_get_uptime)"
    printf "Load      : %s\n" "$(noxxz_get_loadavg)"
    printf "RAM       : $(free -m 2>/dev/null | awk '/Mem:/ {print $3"/"$2" MB"}')\n"
    printf "Disk      : $(df -h "${NOXXX_ROOT}" 2>/dev/null | awk 'NR==2 {print $3"/"$2}')\n"
    printf "\nPM2 List:\n"
    noxxz_pm2 list 2>/dev/null
    printf "\nRunning node processes:\n"
    pgrep -af node 2>/dev/null | head -20
  } > "$report_dir/system.txt"

  if [[ -d "${PM2_HOME:-$HOME/.pm2}/logs" ]]; then
    mkdir -p "$report_dir/pm2-logs"
    cp "${PM2_HOME:-$HOME/.pm2}/logs/${NOXXX_PM2_NAME:-noxxz}-"*.log "$report_dir/pm2-logs/" 2>/dev/null || true
  fi

  if [[ -d "${NOXXX_ROOT}/data/logs" ]]; then
    mkdir -p "$report_dir/app-logs"
    cp "${NOXXX_ROOT}/data/logs/"*.log "$report_dir/app-logs/" 2>/dev/null || true
  fi

  local zipfile="${dl_dir}/noxxz-report-${ts}.zip"
  mkdir -p "$dl_dir"
  if zip -r "$zipfile" "$report_dir" >/dev/null 2>&1; then
    printf " Report tersimpan di:\n"
    printf "   %s\n" "$zipfile"
  else
    cp -r "$report_dir" "$dl_dir/"
    printf " Report tersimpan di:\n"
    printf "   %s/report-%s/\n" "$dl_dir" "$ts"
  fi
  noxxz_hr
}

# ── HELP ──────────────────────────────────────────────────────────────────────
cmd_help() {
  cat <<'EOF'
Penggunaan:
  noxxz                      TUI interaktif (Arrow key + Enter)
  noxxz <subcommand> [args]  Jalankan langsung tanpa TUI

Subcommand:
  noxxz status               Status sistem + layanan (web panel, SSH, PM2)
  noxxz ssh                  Cek port SSH 8022 & 22
  noxxz router               Cek 9Router (opsional, lihat config/noxxz.conf)
  noxxz services             Status semua service yang dipantau
  noxxz log [file] [n]       Pilih file log & tail N baris
  noxxz logs [app]           Live log PM2 (default: noxxz)
  noxxz ping [host]          Ping test ke host/IP
  noxxz uptime               Uptime sistem & waktu sekarang
  noxxz update               pkg update + pkg upgrade
  noxxz restart              Restart server via pm2 (app: noxxz)
  noxxz stop                 Stop server via pm2 (app: noxxz)
  noxxz report               Ekspor diagnosa (zip) ke folder Download
  noxxz help                 Tampilkan panduan ini

Navigasi TUI:
  [Up / Down]   Pindah pilihan
  [Enter]       Pilih menu
  [q / ESC]     Keluar
EOF
}