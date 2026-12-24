#!/usr/bin/env bash
# =============================================================================
# dns-watchdog.sh — Watchdog di Auto-Guarigione + Report (Vorke V1 Roccella)
# Eseguito ogni 60s via dns-watchdog.timer | Supporta: --report, --weekly
# =============================================================================
set -u

HOST_HEADER="🏠 <b>VORKE V1 — ROCCELLA</b>  <code>[REMOTO · GENITORI]</code>"
SEP="━━━━━━━━━━━━━━━━━━━━━━"
ROUTER_IP="192.168.0.1"
RUN_DIR="/run/dns-guardian"
mkdir -p "$RUN_DIR"
NOTIFY_BIN="/usr/local/bin/guardian-notify.sh"
ALERT_COOLDOWN_SEC=3600

log() {
    logger -t dns-watchdog "$1"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"
}

notify() {
    local clean_msg
    clean_msg=$(echo "$1" | sed -E 's/<[^>]+>//g')
    log "$clean_msg"
    if [[ -x "$NOTIFY_BIN" ]]; then
        "$NOTIFY_BIN" "$1"
    fi
}

should_send_alert() {
    local key="$1"
    local sf="${RUN_DIR}/alert_${key}.state"
    local now
    now=$(date +%s)
    if [[ -f "$sf" ]]; then
        local last
        last=$(cat "$sf" 2>/dev/null || echo 0)
        if (( now - last < ALERT_COOLDOWN_SEC )); then
            return 1
        fi
    fi
    echo "$now" > "$sf"
    return 0
}

clear_alert_if_active() {
    local key="$1" label="$2"
    local sf="${RUN_DIR}/alert_${key}.state"
    if [[ -f "$sf" ]]; then
        rm -f "$sf"
        notify "${HOST_HEADER}
✅ <b>${label} Ripristinato</b> · <i>$(date '+%d/%m %H:%M')</i>
${SEP}
Il servizio è tornato pienamente operativo per la rete di casa."
    fi
}

check_dns() {
    local port="$1"
    dig @"127.0.0.1" -p "$port" "cloudflare.com" +time=2 +tries=1 +short 2>/dev/null | grep -E '^[0-9.]+$' >/dev/null
    return $?
}

check_gateway() {
    ping -c 1 -W 1 "$ROUTER_IP" >/dev/null 2>&1
}

check_wan() {
    ping -c 1 -W 2 1.1.1.2 >/dev/null 2>&1 || ping -c 1 -W 2 9.9.9.9 >/dev/null 2>&1
}

ping_avg() {
    local host="$1" timeout="${2:-2}" val
    val=$(ping -c 2 -W "$timeout" "$host" 2>/dev/null | awk -F'/' 'END{if ($5 != "") printf "%.1f", $5}')
    [[ -n "$val" ]] && echo "${val}ms" || echo "N/D"
}

send_status_report() {
    local report_title="${1:-Status Report}"
    local date_str ping_r ping_q9 ping_cf dp_ver ts_ip pi_icon dp_icon ts_icon
    local row total blocked pct total_fmt pi_stats ok_rc fail_rc dnssec_str leap nts_str
    local raw="" cpu_temp ram_pct disk_pct uptime_str reboot_note=""
    local deb_up update_block

    date_str=$(date '+%d/%m %H:%M')
    ping_r=$(ping_avg "$ROUTER_IP" 1)
    ping_q9=$(ping_avg "9.9.9.9" 2)
    ping_cf=$(ping_avg "1.1.1.2" 2)
    dp_ver=$(/usr/local/bin/dnsproxy --version 2>/dev/null | awk '{print $3}' || echo "N/D")
    ts_ip=$(tailscale ip -4 2>/dev/null | head -n1 || echo "N/D")

    pi_icon="🟢"; check_dns 53 || pi_icon="🔴"
    dp_icon="🟢"; check_dns 5353 || dp_icon="🔴"
    ts_icon="🟢"; tailscale status >/dev/null 2>&1 || ts_icon="🔴"

    row=$(pihole-FTL sqlite3 -csv -noheader /etc/pihole/pihole-FTL.db \
        "SELECT COUNT(*), COALESCE(SUM(CASE WHEN status IN (1,4,5,6,7,8,9,10,11,15,16) THEN 1 ELSE 0 END), 0) FROM queries WHERE timestamp >= strftime('%s','now','-24 hours');" \
        2>/dev/null | tr -d '\r' || true)
    total="${row%%,*}"; blocked="${row##*,}"
    if [[ "$total" =~ ^[0-9]+$ && "$total" -gt 0 ]]; then
        pct=$(awk -v b="${blocked:-0}" -v t="$total" 'BEGIN{printf "%.1f", (b*100)/t}')
        total_fmt=$(awk -v n="$total" 'BEGIN{s=sprintf("%d",n); while (s ~ /[0-9][0-9][0-9][0-9]/) sub(/[0-9][0-9][0-9](\.|$)/, ".&", s); print s}')
        pi_stats="<code>${total_fmt}</code> query · <b>${pct}%</b> bloccate"
    else
        pi_stats="attivo (0 query 24h)"
    fi

    ok_rc=$(dig @127.0.0.1 -p 53 sigok.verteiltesysteme.net +dnssec +time=2 +tries=1 2>/dev/null | grep -o "status: [A-Z]*" | awk '{print $2}' | head -n1)
    fail_rc=$(dig @127.0.0.1 -p 53 sigfail.verteiltesysteme.net +time=2 +tries=1 2>/dev/null | grep -o "status: [A-Z]*" | awk '{print $2}' | head -n1)
    [[ "$ok_rc" == "NOERROR" && "$fail_rc" == "SERVFAIL" ]] && dnssec_str="🟢 DNSSEC: <b>Valido</b>" || dnssec_str="⚠️ DNSSEC: <b>Anomalia</b>"

    if command -v chronyc &>/dev/null; then
        leap=$(chronyc tracking 2>/dev/null | awk -F': ' '/Leap status/{print $2}' | xargs)
        if [[ "$leap" != "Normal" ]]; then
            chronyc waitsync 10 0 0 3 >/dev/null 2>&1 || true
            leap=$(chronyc tracking 2>/dev/null | awk -F': ' '/Leap status/{print $2}' | xargs)
        fi
        [[ "$leap" == "Normal" ]] && nts_str="🟢 NTS: <b>Sync</b>" || nts_str="⚠️ NTS: <b>${leap:-N/D}</b>"
    else
        nts_str="⚪ NTS: <b>N/D</b>"
    fi

    for z in /sys/class/thermal/thermal_zone*; do
        if [[ -r "$z/type" && -r "$z/temp" ]]; then
            local t
            t=$(cat "$z/type" 2>/dev/null || true)
            if [[ "$t" == *"x86_pkg_temp"* || "$t" == *"coretemp"* || "$t" == *"acpitz"* ]]; then
                raw=$(cat "$z/temp" 2>/dev/null || true); break
            fi
        fi
    done
    [[ -z "$raw" && -r /sys/class/thermal/thermal_zone0/temp ]] && raw=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || true)
    [[ "$raw" =~ ^[0-9]+$ ]] && cpu_temp="$((raw / 1000))°C" || cpu_temp="N/D"
    ram_pct=$(free -m | awk '/Mem:/ {printf "%d%%", ($3/$2)*100}')
    disk_pct=$(df -h / | awk 'NR==2 {print $5}')
    uptime_str=$(awk '{d=int($1/86400); h=int(($1%86400)/3600); m=int(($1%3600)/60); if (d>0) printf "%dg %dh", d, h; else if (h>0) printf "%dh %dm", h, m; else printf "%dm", m;}' /proc/uptime 2>/dev/null || echo "N/D")

    deb_up=$(apt-get -s upgrade --with-new-pkgs 2>/dev/null | grep -oP '^\d+(?=\s+(aggiornat[oi]|upgraded))' || echo "0")
    if [[ "${deb_up:-0}" -gt 0 ]]; then
        update_block="• Debian: <b>${deb_up}</b> pacchetti in attesa (alle 04:30)"
    else
        update_block="└ Tutti i pacchetti e componenti già aggiornati."
    fi
    [[ -f /var/run/reboot-required ]] && reboot_note="
🔄 <b>Riavvio programmato</b> alla prossima manutenzione (nuovo kernel/librerie)."

    notify "${HOST_HEADER}
✅ <b>${report_title}</b> · <i>${date_str}</i>
${SEP}

🔐 <b>Rete &amp; Sicurezza DNS</b>
├ ${pi_icon} Pi-hole v6: ${pi_stats}
├ ${dp_icon} dnsproxy: <code>${dp_ver}</code> (Quad9 DoH/H2)
├ ${dnssec_str} · ${nts_str}
└ ${ts_icon} Tailscale: <code>${ts_ip}</code> (Mesh OK)

⚡ <b>Latenze</b>
└ Router <code>${ping_r}</code> · Quad9 <code>${ping_q9}</code> · CF <code>${ping_cf}</code>

🖥️ <b>Sistema</b>
└ CPU <code>${cpu_temp}</code> · RAM <code>${ram_pct}</code> · Disco <code>${disk_pct}</code> · Up <code>${uptime_str}</code>

📦 <b>Aggiornamenti</b>
${update_block}${reboot_note}"
}

if [[ "${1:-}" == "--report" ]]; then
    send_status_report "Status Report"
    exit 0
elif [[ "${1:-}" == "--weekly" ]]; then
    send_status_report "Report Settimanale"
    exit 0
fi

DATE=$(date '+%d/%m %H:%M')

# 1. Controllo dnsproxy (Porta 5353)
if check_dns 5353; then
    clear_alert_if_active "dnsproxy" "dnsproxy"
else
    log "ATTENZIONE: dnsproxy (porta 5353) non risponde."

    if ! check_gateway; then
        log "LAN/Gateway ${ROUTER_IP} non raggiungibile. Possibile riavvio router TP-Link. Skip."
        exit 0
    fi

    log "Riavvio di dnsproxy.service in corso..."
    systemctl restart dnsproxy.service
    sleep 3

    if check_dns 5353; then
        rm -f "${RUN_DIR}/alert_dnsproxy.state"
        notify "${HOST_HEADER}
🔄 <b>Auto-Healing Riuscito</b> · <i>${DATE}</i>
${SEP}
<code>dnsproxy</code> riavviato e ripristinato su <code>:5353</code>. Risoluzione DoQ/DoH attiva."
    else
        if ! check_wan; then
            log "Connessione WAN/Fibra assente (ONT non allineato). dnsproxy in attesa di connettività."
        elif should_send_alert "dnsproxy"; then
            notify "${HOST_HEADER}
🚨 <b>ALLERTA CRITICA DNS</b> · <i>${DATE}</i>
${SEP}
❌ <code>dnsproxy</code> non risponde su <code>:5353</code> neanche dopo il riavvio automatico.
🔧 Verifica da remoto: <code>sudo systemctl status dnsproxy</code>"
        fi
    fi
fi

# 2. Controllo Pi-hole FTL (Porta 53)
if check_dns 53; then
    clear_alert_if_active "pihole" "Pi-hole FTL"
else
    log "ATTENZIONE: Pi-hole FTL (porta 53) non risponde."
    if ! check_gateway; then
        log "Gateway ${ROUTER_IP} non raggiungibile. Skip riavvio pihole-FTL."
        exit 0
    fi

    log "Riavvio di pihole-FTL.service in corso..."
    systemctl restart pihole-FTL.service
    sleep 3

    if check_dns 53; then
        rm -f "${RUN_DIR}/alert_pihole.state"
        notify "${HOST_HEADER}
🔄 <b>Auto-Healing Riuscito</b> · <i>${DATE}</i>
${SEP}
<code>pihole-FTL</code> riavviato e ripristinato su <code>:53</code>. DNS e ad-blocking attivi per casa."
    elif should_send_alert "pihole"; then
        notify "${HOST_HEADER}
🚨 <b>ALLERTA CRITICA DNS</b> · <i>${DATE}</i>
${SEP}
❌ <code>pihole-FTL</code> (porta 53) continua a non rispondere dopo il riavvio!
🔧 Verifica da remoto: <code>sudo systemctl status pihole-FTL</code>"
    fi
fi

# 3. Controllo Tailscale
if tailscale status >/dev/null 2>&1; then
    clear_alert_if_active "tailscale" "Tailscale"
else
    log "ATTENZIONE: Demone Tailscale disconnesso o non attivo."
    systemctl restart tailscaled.service
    sleep 3
    if tailscale status >/dev/null 2>&1; then
        rm -f "${RUN_DIR}/alert_tailscale.state"
        notify "${HOST_HEADER}
🔄 <b>Tailscale Ripristinato</b> · <i>${DATE}</i>
${SEP}
🔗 Nodo Vorke nuovamente raggiungibile via mesh da Perugia."
    elif should_send_alert "tailscale"; then
        log "Tailscale ancora non connesso dopo riavvio."
    fi
fi
