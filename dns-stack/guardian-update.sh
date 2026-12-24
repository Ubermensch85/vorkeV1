#!/usr/bin/env bash
# =============================================================================
# guardian-update.sh — Agente di Aggiornamento Sicuro con Rollback Automatico
# Host: Vorke V1 Plus (Roccella — Remoto / Casa Genitori)
# Politica: Modalità Conservativa + Safe Reboot (solo con 0 errori e 0 SSH attive)
# =============================================================================
set -uo pipefail

# ── Identità Host & Configurazione ───────────────────────────────────────────
HOST_HEADER="🏠 <b>VORKE V1 — ROCCELLA</b>  <code>[REMOTO · GENITORI]</code>"
SEP="━━━━━━━━━━━━━━━━━━━━━━"
ROUTER_IP="192.168.0.1"
LOCK_FILE="/run/guardian-update.lock"
NOTIFY_BIN="/usr/local/bin/guardian-notify.sh"
DNSPROXY_BIN="/usr/local/bin/dnsproxy"
DNSPROXY_BAK="/usr/local/bin/dnsproxy.bak"
LOG_FILE="/tmp/guardian-update-$(date +'%Y%m%d-%H%M%S').log"

exec 200>"$LOCK_FILE"
flock -n 200 || { echo "Aggiornamento già in corso. Esco."; exit 0; }

# ── Healthchecks.io ──────────────────────────────────────────────────────────
[[ -f "/etc/dns-guardian/healthchecks.conf" ]] && source "/etc/dns-guardian/healthchecks.conf"

hc_ping() {
    local url="${1:-}" suffix="${2:-}"
    [[ -n "$url" ]] && curl -fsS -m 10 --retry 3 -o /dev/null "${url}${suffix}" 2>/dev/null || true
}

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

html_escape() {
    printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

notify() {
    local clean_msg
    clean_msg=$(echo "$1" | sed -E 's/<[^>]+>//g')
    echo -e "\n$clean_msg\n" | tee -a "$LOG_FILE"

    if [[ -x "$NOTIFY_BIN" ]]; then
        "$NOTIFY_BIN" "$1"
    fi
}

# ── Raccolta Metriche Armonizzate ────────────────────────────────────────────
ping_avg() {
    local host="$1" timeout="${2:-2}" val
    val=$(ping -c 2 -W "$timeout" "$host" 2>/dev/null | awk -F'/' 'END{if ($5 != "") printf "%.1f", $5}')
    [[ -n "$val" ]] && echo "${val}ms" || echo "N/D"
}

get_pihole_stats() {
    local row total blocked pct total_fmt
    row=$(pihole-FTL sqlite3 -csv -noheader /etc/pihole/pihole-FTL.db \
        "SELECT COUNT(*), COALESCE(SUM(CASE WHEN status IN (1,4,5,6,7,8,9,10,11,15,16) THEN 1 ELSE 0 END), 0) FROM queries WHERE timestamp >= strftime('%s','now','-24 hours');" \
        2>/dev/null | tr -d '\r' || true)
    total="${row%%,*}"
    blocked="${row##*,}"
    if [[ "$total" =~ ^[0-9]+$ && "$total" -gt 0 ]]; then
        pct=$(awk -v b="${blocked:-0}" -v t="$total" 'BEGIN{printf "%.1f", (b*100)/t}')
        total_fmt=$(awk -v n="$total" 'BEGIN{s=sprintf("%d",n); while (s ~ /[0-9][0-9][0-9][0-9]/) sub(/[0-9][0-9][0-9](\.|$)/, ".&", s); print s}')
        echo "<code>${total_fmt}</code> query · <b>${pct}%</b> bloccate"
    else
        echo "attivo (0 query 24h)"
    fi
}

check_dnssec_status() {
    local ok_rc fail_rc
    ok_rc=$(dig @127.0.0.1 -p 53 sigok.verteiltesysteme.net +dnssec +time=2 +tries=1 2>/dev/null | grep -o "status: [A-Z]*" | awk '{print $2}' | head -n1)
    fail_rc=$(dig @127.0.0.1 -p 53 sigfail.verteiltesysteme.net +time=2 +tries=1 2>/dev/null | grep -o "status: [A-Z]*" | awk '{print $2}' | head -n1)
    if [[ "$ok_rc" == "NOERROR" && "$fail_rc" == "SERVFAIL" ]]; then
        echo "🟢 DNSSEC: <b>Valido</b>"
    else
        echo "⚠️ DNSSEC: <b>Anomalia</b>"
    fi
}

check_nts_status() {
    if command -v chronyc &>/dev/null; then
        local leap
        leap=$(chronyc tracking 2>/dev/null | awk -F': ' '/Leap status/{print $2}' | xargs)
        if [[ "$leap" != "Normal" ]]; then
            chronyc waitsync 10 0 0 3 >/dev/null 2>&1 || true
            leap=$(chronyc tracking 2>/dev/null | awk -F': ' '/Leap status/{print $2}' | xargs)
        fi
        [[ "$leap" == "Normal" ]] && echo "🟢 NTS: <b>Sync</b>" || echo "⚠️ NTS: <b>${leap:-N/D}</b>"
    else
        echo "⚪ NTS: <b>N/D</b>"
    fi
}

get_cpu_temp() {
    local raw=""
    for z in /sys/class/thermal/thermal_zone*; do
        if [[ -r "$z/type" && -r "$z/temp" ]]; then
            local t
            t=$(cat "$z/type" 2>/dev/null || true)
            if [[ "$t" == *"x86_pkg_temp"* || "$t" == *"coretemp"* || "$t" == *"acpitz"* ]]; then
                raw=$(cat "$z/temp" 2>/dev/null || true)
                break
            fi
        fi
    done
    [[ -z "$raw" && -r /sys/class/thermal/thermal_zone0/temp ]] && raw=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || true)
    [[ "$raw" =~ ^[0-9]+$ ]] && echo "$((raw / 1000))°C" || echo "N/D"
}

get_uptime_short() {
    awk '{
        d=int($1/86400); h=int(($1%86400)/3600); m=int(($1%3600)/60);
        if (d>0) printf "%dg %dh", d, h;
        else if (h>0) printf "%dh %dm", h, m;
        else printf "%dm", m;
    }' /proc/uptime 2>/dev/null || echo "N/D"
}

log "=== Avvio Procedura di Aggiornamento Sicuro Guardian (Roccella) ==="
hc_ping "${HC_GUARDIAN_UPDATE_URL:-}" "/start"

# Pre-flight check: verifica che la catena DNS sia integra prima di toccare il sistema
if ! dig @127.0.0.1 -p 53 cloudflare.com +short +time=2 +tries=1 >/dev/null 2>&1; then
    DATE=$(date '+%d/%m %H:%M')
    log "ERRORE: Risoluzione DNS locale attualmente non funzionante. Aggiornamento annullato per sicurezza."
    notify "${HOST_HEADER}
⚠️ <b>Manutenzione Annullata</b> · <i>${DATE}</i>
${SEP}
La catena DNS locale presenta anomalie prima dell'aggiornamento.
Nessuna modifica effettuata per proteggere la connessione di casa."
    hc_ping "${HC_GUARDIAN_UPDATE_URL:-}" "/fail"
    rm -f "$LOG_FILE"
    exit 1
fi

UPDATED_ITEMS=()
ERRORS=()

# -----------------------------------------------------------------------------
# 1. Aggiornamento Pacchetti Debian (Modalità Conservativa — no rimozioni)
# -----------------------------------------------------------------------------
log "1. Aggiornamento pacchetti Debian (modalità sicura)..."
export DEBIAN_FRONTEND=noninteractive
apt-get update >> "$LOG_FILE" 2>&1 || true

SIM_OUT=$(apt-get -s upgrade --with-new-pkgs 2>/dev/null || true)
UPGRADABLE=$(echo "$SIM_OUT" | grep -oP '^\d+(?=\s+(aggiornat[oi]|upgraded))' || echo "0")
HELD_BACK=$(echo "$SIM_OUT" | grep -oP '\d+(?=\s+(non aggiornat[oi]|not upgraded))' || echo "0")

if [[ "${UPGRADABLE:-0}" -gt 0 ]]; then
    if apt-get upgrade -y --with-new-pkgs \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold" >> "$LOG_FILE" 2>&1; then
        UPDATED_ITEMS+=("Debian &amp; APT: <b>${UPGRADABLE}</b> pacchetti aggiornati")
    else
        ERRORS+=("Errore durante apt-get upgrade")
    fi
    apt-get autoclean -y >> "$LOG_FILE" 2>&1 || true
fi

# -----------------------------------------------------------------------------
# 2. Aggiornamento dnsproxy con Verifica Reale (:5353) e Rollback Automatico
# -----------------------------------------------------------------------------
log "2. Verifica nuova versione di AdGuard dnsproxy da GitHub..."
CURRENT_VER=$($DNSPROXY_BIN --version 2>/dev/null | awk '{print $3}' || echo "none")
LATEST_VER=$(curl -sIL -o /dev/null -w '%{url_effective}' --max-time 10 https://github.com/AdguardTeam/dnsproxy/releases/latest 2>/dev/null | awk -F'/' '{print $NF}' || true)
if [[ -z "$LATEST_VER" || ! "$LATEST_VER" =~ ^v[0-9] ]]; then
    LATEST_VER=$(curl -fsSL --max-time 10 https://api.github.com/repos/AdguardTeam/dnsproxy/releases/latest 2>/dev/null | grep -oP '"tag_name":\s*"\K[^"]+' || true)
fi

if [[ -n "$LATEST_VER" && "$CURRENT_VER" != "$LATEST_VER" ]]; then
    log "Nuova versione disponibile per dnsproxy: $CURRENT_VER -> $LATEST_VER"
    URL="https://github.com/AdguardTeam/dnsproxy/releases/download/${LATEST_VER}/dnsproxy-linux-amd64-${LATEST_VER}.tar.gz"
    TMP_DIR=$(mktemp -d /tmp/dnsproxy-update.XXXXXX)

    if curl -fsSL --max-time 30 "$URL" -o "$TMP_DIR/dnsproxy.tar.gz" && tar -xzf "$TMP_DIR/dnsproxy.tar.gz" -C "$TMP_DIR"; then
        NEW_BIN="$TMP_DIR/linux-amd64/dnsproxy"
        if [[ -x "$NEW_BIN" ]] && "$NEW_BIN" --version >/dev/null 2>&1; then
            log "Creazione backup preventivo di dnsproxy..."
            cp -p "$DNSPROXY_BIN" "$DNSPROXY_BAK"

            systemctl stop dnsproxy.service
            install -m 0755 "$NEW_BIN" "$DNSPROXY_BIN"
            systemctl start dnsproxy.service
            sleep 3

            if dig @127.0.0.1 -p 5353 cloudflare.com +short +time=2 +tries=1 >/dev/null 2>&1; then
                log "dnsproxy aggiornato con successo a $LATEST_VER e test di risoluzione superato!"
                UPDATED_ITEMS+=("dnsproxy: <code>${CURRENT_VER}</code> → <code>${LATEST_VER}</code>")
                rm -f "$DNSPROXY_BAK"
            else
                log "CRITICO: dnsproxy $LATEST_VER non risponde alle query! Avvio ROLLBACK immediato..."
                systemctl stop dnsproxy.service
                cp -f "$DNSPROXY_BAK" "$DNSPROXY_BIN"
                systemctl start dnsproxy.service
                sleep 2
                ERRORS+=("dnsproxy ${LATEST_VER} non risponde su :5353 — eseguito rollback a ${CURRENT_VER}")
                notify "${HOST_HEADER}
⚠️ <b>ROLLBACK ESEGUITO</b> · <i>$(date '+%d/%m %H:%M')</i>
${SEP}
Il nuovo <code>dnsproxy ${LATEST_VER}</code> non rispondeva su <code>:5353</code>.
Ripristinata immediatamente la versione stabile <code>${CURRENT_VER}</code> senza disservizi!"
            fi
        else
            ERRORS+=("Binario dnsproxy scaricato non valido")
        fi
    else
        ERRORS+=("Download release dnsproxy fallito")
    fi
    rm -rf "$TMP_DIR"
else
    log "dnsproxy è già all'ultima versione ($CURRENT_VER)."
fi

# -----------------------------------------------------------------------------
# 3. Aggiornamento Pi-hole v6 (solo se disponibile nuova versione)
# -----------------------------------------------------------------------------
log "3. Controllo aggiornamenti Pi-hole..."
if command -v pihole &>/dev/null; then
    PIHOLE_BEFORE=$(pihole -v 2>/dev/null || true)
    PIHOLE_NEEDS_UP=0
    while read -r line; do
        cur=$(echo "$line" | grep -oP 'version is \K[^ ]+' || true)
        lat=$(echo "$line" | grep -oP '\(Latest: \K[^)]+' || true)
        if [[ -n "$cur" && -n "$lat" && "$cur" != "$lat" && "$lat" != "ERROR" ]]; then
            PIHOLE_NEEDS_UP=1
        fi
    done <<< "$PIHOLE_BEFORE"

    if [[ $PIHOLE_NEEDS_UP -eq 1 ]]; then
        if pihole -up >> "$LOG_FILE" 2>&1; then
            UPDATED_ITEMS+=("Pi-hole v6 aggiornato")
        else
            ERRORS+=("Errore durante aggiornamento Pi-hole")
        fi
        sleep 2
        if ! dig @127.0.0.1 -p 53 cloudflare.com +short +time=2 +tries=1 >/dev/null 2>&1; then
            log "Tentativo riavvio pihole-FTL..."
            systemctl restart pihole-FTL.service
            sleep 2
        fi
    else
        log "Pi-hole è già all'ultima versione."
    fi
fi

# -----------------------------------------------------------------------------
# 4. Verifica Finale Catena & Auto-Healing
# -----------------------------------------------------------------------------
DNS_OK=1
if ! dig @127.0.0.1 -p 5353 cloudflare.com +short +time=2 +tries=1 >/dev/null 2>&1; then
    systemctl restart dnsproxy.service
    sleep 2
fi
if ! dig @127.0.0.1 -p 53 cloudflare.com +short +time=2 +tries=1 >/dev/null 2>&1; then
    systemctl restart pihole-FTL.service
    sleep 2
fi
if ! dig @127.0.0.1 -p 53 cloudflare.com +short +time=2 +tries=1 >/dev/null 2>&1; then
    DNS_OK=0
    ERRORS+=("Pi-hole (porta 53) non risponde al test finale")
fi
if ! dig @127.0.0.1 -p 5353 cloudflare.com +short +time=2 +tries=1 >/dev/null 2>&1; then
    DNS_OK=0
    ERRORS+=("dnsproxy (porta 5353) non risponde al test finale")
fi
if ! tailscale status >/dev/null 2>&1; then
    systemctl restart tailscaled.service
    sleep 2
fi

# -----------------------------------------------------------------------------
# 5. Metriche e Report Telegram Armonizzato
# -----------------------------------------------------------------------------
log "4. Raccolta metriche di performance..."
DATE=$(date '+%d/%m %H:%M')
PING_ROUTER=$(ping_avg "$ROUTER_IP" 1)
PING_QUAD9=$(ping_avg "9.9.9.9" 2)
PING_CF=$(ping_avg "1.1.1.2" 2)
INSTALLED_DNSPROXY=$($DNSPROXY_BIN --version 2>/dev/null | awk '{print $3}' || echo "N/D")
TAILSCALE_IP=$(tailscale ip -4 2>/dev/null | head -n1 || echo "N/D")
PI_ICON="🟢"; dig @127.0.0.1 -p 53 cloudflare.com +short +time=1 >/dev/null 2>&1 || PI_ICON="🔴"
DP_ICON="🟢"; dig @127.0.0.1 -p 5353 cloudflare.com +short +time=1 >/dev/null 2>&1 || DP_ICON="🔴"
TS_ICON="🟢"; tailscale status >/dev/null 2>&1 || TS_ICON="🔴"
PIHOLE_STATS=$(get_pihole_stats)
DNSSEC_STR=$(check_dnssec_status)
NTS_STR=$(check_nts_status)
CPU_TEMP=$(get_cpu_temp)
RAM_PCT=$(free -m | awk '/Mem:/ {printf "%d%%", ($3/$2)*100}')
DISK_PCT=$(df -h / | awk 'NR==2 {print $5}')
UPTIME_STR=$(get_uptime_short)

EXTRA_NOTES=""
if [[ "${HELD_BACK:-0}" -gt 0 ]]; then
    EXTRA_NOTES="${EXTRA_NOTES}
ℹ️ <b>${HELD_BACK}</b> pacchetti trattenuti (richiedono verifica manuale)."
fi
SCHEDULE_REBOOT=0
if [[ -f /var/run/reboot-required ]]; then
    if [[ $DNS_OK -eq 1 && ${#ERRORS[@]} -eq 0 ]]; then
        if [[ -z "$(who 2>/dev/null || true)" ]]; then
            SCHEDULE_REBOOT=1
            EXTRA_NOTES="${EXTRA_NOTES}
🔄 <b>Riavvio automatico programmato</b> tra 1 minuto (nuovo kernel/librerie)."
        else
            EXTRA_NOTES="${EXTRA_NOTES}
⚠️ <b>Riavvio rimandato</b> (sessione SSH attiva — richiesto riavvio manuale)."
        fi
    else
        EXTRA_NOTES="${EXTRA_NOTES}
⚠️ <b>Riavvio annullato</b> per sicurezza (anomalie rilevate durante la manutenzione)."
    fi
fi

if [[ $DNS_OK -eq 0 || ${#ERRORS[@]} -gt 0 ]]; then
    ERR_TXT=$(printf "❌ %s\n" "${ERRORS[@]}")
    REPORT="${HOST_HEADER}
🚨 <b>Manutenzione con Anomalie</b> · <i>${DATE}</i>
${SEP}
${ERR_TXT}

🔐 <b>Stato Servizi</b>
├ ${PI_ICON} Pi-hole v6 · ${DP_ICON} dnsproxy · ${TS_ICON} Tailscale
└ ${DNSSEC_STR} · ${NTS_STR}

⚡ Router <code>${PING_ROUTER}</code> · Quad9 <code>${PING_QUAD9}</code> · CF <code>${PING_CF}</code>
🖥️ CPU <code>${CPU_TEMP}</code> · RAM <code>${RAM_PCT}</code> · Disco <code>${DISK_PCT}</code>${EXTRA_NOTES}"
    notify "$REPORT"
elif [[ ${#UPDATED_ITEMS[@]} -gt 0 || -n "$EXTRA_NOTES" ]]; then
    if [[ ${#UPDATED_ITEMS[@]} -gt 0 ]]; then
        UPDATE_BLOCK=$(printf "• %s\n" "${UPDATED_ITEMS[@]}")
    else
        UPDATE_BLOCK="└ Tutti i pacchetti e componenti già aggiornati."
    fi

    REPORT="${HOST_HEADER}
✅ <b>Manutenzione Giornaliera</b> · <i>${DATE}</i>
${SEP}

🔐 <b>Rete &amp; Sicurezza DNS</b>
├ ${PI_ICON} Pi-hole v6: ${PIHOLE_STATS}
├ ${DP_ICON} dnsproxy: <code>${INSTALLED_DNSPROXY}</code> (Quad9 DoH/H2)
├ ${DNSSEC_STR} · ${NTS_STR}
└ ${TS_ICON} Tailscale: <code>${TAILSCALE_IP}</code> (Mesh OK)

⚡ <b>Latenze</b>
└ Router <code>${PING_ROUTER}</code> · Quad9 <code>${PING_QUAD9}</code> · CF <code>${PING_CF}</code>

🖥️ <b>Sistema</b>
└ CPU <code>${CPU_TEMP}</code> · RAM <code>${RAM_PCT}</code> · Disco <code>${DISK_PCT}</code> · Up <code>${UPTIME_STR}</code>

📦 <b>Aggiornamenti (Modalità Sicura)</b>
${UPDATE_BLOCK}${EXTRA_NOTES}"
    notify "$REPORT"
else
    log "Nessun aggiornamento né anomalia: notifica Telegram omessa (stato OK confermato via Healthchecks.io)."
fi

if [[ $DNS_OK -eq 1 && ${#ERRORS[@]} -eq 0 ]]; then
    hc_ping "${HC_GUARDIAN_UPDATE_URL:-}"
else
    hc_ping "${HC_GUARDIAN_UPDATE_URL:-}" "/fail"
fi
log "=== Procedura completata ==="
rm -f "$LOG_FILE"
if [[ $SCHEDULE_REBOOT -eq 1 ]]; then
    logger -t guardian-update "Riavvio automatico programmato (+1 min) per /var/run/reboot-required."
    /sbin/shutdown -r +1 "Guardian Safe Reboot: applicazione nuovo kernel/librerie" >/dev/null 2>&1 || true
fi
[[ $DNS_OK -eq 1 ]] && exit 0 || exit 1
