#!/usr/bin/env bash
# =============================================================================
# guardian-notify.sh — Modulo di Notifica Telegram per Vorke V1 (Roccella)
# =============================================================================
set -u

SERVER_TAG="🏠 <b>VORKE V1 — ROCCELLA</b>  <code>[REMOTO · GENITORI]</code>"
RAW_MESSAGE="${1:-}"

if [[ -z "$RAW_MESSAGE" ]]; then
    echo "Errore: Messaggio vuoto." >&2
    exit 1
fi

# Evita di duplicare l'intestazione se il messaggio è già formattato con header Vorke
if [[ "$RAW_MESSAGE" == 🏠* ]]; then
    FULL_MESSAGE="$RAW_MESSAGE"
else
    FULL_MESSAGE="${SERVER_TAG}
${RAW_MESSAGE}"
fi

# 1. Controllo token in file di configurazione di sistema o utente
for conf in "/etc/dns-guardian/telegram.conf" "/home/ubermensch/.config/dns-guardian/telegram.conf"; do
    if [[ -f "$conf" ]]; then
        # shellcheck source=/dev/null
        source "$conf"
        break
    fi
done

if [[ -n "${TELEGRAM_BOT_TOKEN:-}" && -n "${TELEGRAM_CHAT_ID:-}" ]]; then
    curl -s -m 10 -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
        --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
        --data-urlencode "text=${FULL_MESSAGE}" \
        --data-urlencode "parse_mode=HTML" > /dev/null 2>&1
    exit 0
fi

# 2. Fallback a telegram-send locale se presente
if [[ -x "/home/ubermensch/BotServer_Public/telegram-send" ]]; then
    /home/ubermensch/BotServer_Public/telegram-send "$FULL_MESSAGE" 2>/dev/null && exit 0
fi

# 3. Fallback di sistema
if [[ -x "/usr/local/bin/telegram-send" ]]; then
    /usr/local/bin/telegram-send "$FULL_MESSAGE" 2>/dev/null && exit 0
fi

# Log su syslog/journal se non è stato possibile inviare su Telegram
logger -t dns-guardian "$RAW_MESSAGE"
