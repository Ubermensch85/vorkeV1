#!/usr/bin/env bash
# =============================================================================
# daily-report.sh — Scheda Stato Rapido per Bot Telegram (/status) — Vorke V1
# =============================================================================
set -u

HOST_HEADER="🏠 <b>VORKE V1 — ROCCELLA</b>  <code>[REMOTO · GENITORI]</code>"
SEP="━━━━━━━━━━━━━━━━━━━━━━"
ROUTER_IP="192.168.0.1"
TR_AUTH="${TRANSMISSION_AUTH:-transmission:transmission}"
DATE=$(date '+%d/%m %H:%M')

ping_avg() {
    local host="$1" timeout="${2:-2}" val
    val=$(ping -c 2 -W "$timeout" "$host" 2>/dev/null | awk -F'/' 'END{if ($5 != "") printf "%.1f", $5}')
    [[ -n "$val" ]] && echo "${val}ms" || echo "N/D"
}

svc_icon() {
    systemctl is-active --quiet "$1" 2>/dev/null && echo "🟢" || echo "🔴"
}

S_PIHOLE=$(svc_icon pihole-FTL)
S_DNSPROXY=$(svc_icon dnsproxy)
S_TAIL=$(svc_icon tailscaled)

# Pi-hole 24h stats
ROW=$(pihole-FTL sqlite3 -csv -noheader /etc/pihole/pihole-FTL.db \
    "SELECT COUNT(*), COALESCE(SUM(CASE WHEN status IN (1,4,5,6,7,8,9,10,11,15,16) THEN 1 ELSE 0 END), 0) FROM queries WHERE timestamp >= strftime('%s','now','-24 hours');" \
    2>/dev/null | tr -d '\r' || true)
TOTAL="${ROW%%,*}"; BLOCKED="${ROW##*,}"
if [[ "$TOTAL" =~ ^[0-9]+$ && "$TOTAL" -gt 0 ]]; then
    PCT=$(awk -v b="${BLOCKED:-0}" -v t="$TOTAL" 'BEGIN{printf "%.1f", (b*100)/t}')
    TOTAL_FMT=$(awk -v n="$TOTAL" 'BEGIN{s=sprintf("%d",n); while (s ~ /[0-9][0-9][0-9][0-9]/) sub(/[0-9][0-9][0-9](\.|$)/, ".&", s); print s}')
    PIHOLE_STATS="<code>${TOTAL_FMT}</code> query · <b>${PCT}%</b> bloccate"
else
    PIHOLE_STATS="attivo"
fi

DP_VER=$(/usr/local/bin/dnsproxy --version 2>/dev/null | awk '{print $3}' || echo "N/D")
TS_IP=$(tailscale ip -4 2>/dev/null | head -n1 || echo "N/D")

OK_RC=$(dig @127.0.0.1 -p 53 sigok.verteiltesysteme.net +dnssec +time=2 +tries=1 2>/dev/null | grep -o "status: [A-Z]*" | awk '{print $2}' | head -n1)
FAIL_RC=$(dig @127.0.0.1 -p 53 sigfail.verteiltesysteme.net +time=2 +tries=1 2>/dev/null | grep -o "status: [A-Z]*" | awk '{print $2}' | head -n1)
[[ "$OK_RC" == "NOERROR" && "$FAIL_RC" == "SERVFAIL" ]] && DNSSEC_STR="🟢 DNSSEC: <b>Valido</b>" || DNSSEC_STR="⚠️ DNSSEC: <b>Anomalia</b>"

if command -v chronyc &>/dev/null; then
    LEAP=$(chronyc tracking 2>/dev/null | awk -F': ' '/Leap status/{print $2}' | xargs)
    [[ "$LEAP" == "Normal" ]] && NTS_STR="🟢 NTS: <b>Sync</b>" || NTS_STR="⚠️ NTS: <b>${LEAP:-N/D}</b>"
else
    NTS_STR="⚪ NTS: <b>N/D</b>"
fi

PING_ROUTER=$(ping_avg "$ROUTER_IP" 1)
PING_QUAD9=$(ping_avg "9.9.9.9" 2)
PING_CF=$(ping_avg "1.1.1.2" 2)

RAW_TEMP=""
for z in /sys/class/thermal/thermal_zone*; do
    if [[ -r "$z/type" && -r "$z/temp" ]]; then
        T=$(cat "$z/type" 2>/dev/null || true)
        if [[ "$T" == *"x86_pkg_temp"* || "$T" == *"coretemp"* || "$T" == *"acpitz"* ]]; then
            RAW_TEMP=$(cat "$z/temp" 2>/dev/null || true); break
        fi
    fi
done
[[ -z "$RAW_TEMP" && -r /sys/class/thermal/thermal_zone0/temp ]] && RAW_TEMP=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || true)
[[ "$RAW_TEMP" =~ ^[0-9]+$ ]] && CPU_TEMP="$((RAW_TEMP / 1000))°C" || CPU_TEMP="N/D"
RAM_PCT=$(free -m | awk '/Mem:/ {printf "%d%%", ($3/$2)*100}')
DISK_PCT=$(df -h / | awk 'NR==2 {print $5}')
UPTIME_STR=$(awk '{d=int($1/86400); h=int(($1%86400)/3600); m=int(($1%3600)/60); if (d>0) printf "%dg %dh", d, h; else if (h>0) printf "%dh %dm", h, m; else printf "%dm", m;}' /proc/uptime 2>/dev/null || echo "N/D")
UPDATES=$(apt-get -s upgrade 2>/dev/null | grep -oP '^\d+(?=\s+(aggiornat[oi]|upgraded))' || echo "0")

echo "${HOST_HEADER}"
echo "📊 <b>Stato Sistema</b> · <i>${DATE}</i>"
echo "${SEP}"
echo ""
echo "🔐 <b>Rete &amp; Sicurezza DNS</b>"
echo "├ ${S_PIHOLE} Pi-hole v6: ${PIHOLE_STATS}"
echo "├ ${S_DNSPROXY} dnsproxy: <code>${DP_VER}</code> (DoQ + DoH/H2)"
echo "├ ${DNSSEC_STR} · ${NTS_STR}"
echo "└ ${S_TAIL} Tailscale: <code>${TS_IP}</code>"
echo ""
echo "⚡ <b>Latenze</b>"
echo "└ Router <code>${PING_ROUTER}</code> · Quad9 <code>${PING_QUAD9}</code> · CF <code>${PING_CF}</code>"
echo ""
echo "🖥️ <b>Sistema</b>"
echo "└ CPU <code>${CPU_TEMP}</code> · RAM <code>${RAM_PCT}</code> · Disco <code>${DISK_PCT}</code> · Up <code>${UPTIME_STR}</code>"
echo "└ 📦 Pacchetti aggiornabili: <b>${UPDATES}</b>"

if [[ -f /var/run/reboot-required ]]; then
    echo "⚠️ <b>Riavvio manuale consigliato</b> (nuovo kernel)."
fi

# Mostra sezione multimediale solo se Transmission è attivo
if systemctl is-active --quiet transmission-daemon 2>/dev/null && command -v transmission-remote &>/dev/null; then
    DL=$(transmission-remote -n "$TR_AUTH" -l 2>/dev/null | grep -c "Downloading" || echo 0)
    UP=$(transmission-remote -n "$TR_AUTH" -l 2>/dev/null | grep -c "Seeding" || echo 0)
    echo ""
    echo "⬇️ <b>Transmission</b>"
    echo "└ DL: <b>${DL}</b> · UP: <b>${UP}</b>"
fi
