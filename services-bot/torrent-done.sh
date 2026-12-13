#!/bin/bash
# =============================================================================
# Transmission hook: Post-torrent completion (Vorke V1 Plus)
# =============================================================================
# Environment variables: TR_TORRENT_DIR, TR_TORRENT_NAME, TR_TORRENT_ID

LOG="/var/lib/transmission-daemon/torrent-done.log"

{
  echo "=== Torrent completed: $(date) ==="
  echo "DIR: $TR_TORRENT_DIR | NAME: $TR_TORRENT_NAME | ID: $TR_TORRENT_ID"
} >> "$LOG" 2>/dev/null || true

CATEGORY=""
if [ -n "$TR_TORRENT_DIR" ] && [ -n "$TR_TORRENT_NAME" ]; then
    OUTPUT=$(/usr/local/bin/torrent-sort.py "$TR_TORRENT_DIR" "$TR_TORRENT_NAME" "$TR_TORRENT_ID" 2>&1 || true)
    echo "$OUTPUT" >> "$LOG" 2>/dev/null || true
    CATEGORY=$(echo "$OUTPUT" | grep -o 'CATEGORY=[a-zA-Z0-9_]*' | tail -n1 | cut -d= -f2)
fi

if [ -x /usr/local/bin/telegram-send ]; then
    if [ -n "$CATEGORY" ]; then
        /usr/local/bin/telegram-send "✅ <b>Download Completato:</b> $TR_TORRENT_NAME (Smistato in $CATEGORY)"
    else
        /usr/local/bin/telegram-send "✅ <b>Download Completato:</b> $TR_TORRENT_NAME"
    fi
fi

exit 0
