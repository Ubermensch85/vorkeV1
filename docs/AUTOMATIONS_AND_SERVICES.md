# Automazioni e Servizi di Background

## 1. Pulizia Symlink Multimediali (`symlink-cleaner.py`)

Servizio demone continuo (`symlink-cleaner.service`) che monitora le directory dei contenuti multimediali:
- Directory controllate: `/home/ubermensch/Scaricati/Film` e `/home/ubermensch/Scaricati/SerieTV`
- Rileva ricorsivamente tutti i symlink la cui destinazione non esiste più (ad es. file eliminati o spostati).
- Rimuove i link orfani e provvede alla pulizia automatica delle directory vuote.
- Scrive i dettagli operativi nel log `/var/log/symlink-cleaner.log`.

---

## 2. Smistamento Automatico Download & Plex (`torrent-sort.py`)

Hook eseguito da Transmission al termine del download di un torrent:
1. Analizza il nome del torrent e della cartella mediante pattern regex avanzati per identificare serie TV (es. `S01E02`, `1x05`, `Stagione 1`, `ep02`).
2. Crea collegamenti simbolici strutturati nella rispettiva directory di destinazione (`Film` o `SerieTV`).
3. Notifica l'API del media server Plex per avviare la scansione immediata della sezione aggiornata (`/library/sections/{id}/refresh?X-Plex-Token=...`).
4. Invia una notifica Telegram all'utente tramite `torrent-done.sh`.

---

## 3. Bot Diagnostico Telegram (`my_bot.py`)

Bot interattivo (`telegram-bot.service`) in ascolto via long-polling per il controllo rapido dello stato del server:

- `/status` o `/start`: Genera una scheda visiva del server con stato aggiornamenti pacchetti, occupazione disco, conteggio ad bloccati, stato servizi critici (Pi-hole, dnsproxy, Tailscale) e torrent attivi.
- `/pihole`: Statistiche in tempo reale da Pi-hole v6 API (query totali, percentuali di blocco, domini in gravity).
- `/tailscale`: Elenco nodi connessi con IP e stato della VPN mesh.
- `/torrent`: Lista torrent attivi e percentuali di completamento.
- `/reboot`: Riavvio sicuro del server da remoto.

---

## 4. Aggiornamenti Notturni, Safe Reboot e Monitoraggio Armonizzato

La manutenzione e il monitoraggio del Vorke sono armonizzati con il nodo gemello **ProDesk 600** (Perugia) per azzerare il rumore sulle notifiche mantenendo copertura totale sui guasti:

- **`guardian-update.timer` / `guardian-update.sh`** (esecuzione notturna):
  - Esegue `apt-get update && apt-get dist-upgrade` in modalità non interattiva tramite il drop-in `system-tuning/99guardian-local`, aggiorna Pi-hole Gravity e verifica nuove release di `dnsproxy`.
  - **Safe Reboot controllato:** se un aggiornamento kernel/librerie crea `/var/run/reboot-required`, verifica la stabilità del sistema e pianifica un riavvio pulito (con ripristino automatico di rete, DNS, Tailscale e sincronizzazione oraria `chronyc waitsync`).
  - **Policy Telegram silenziosa (*no-op*):** se la manutenzione non applica aggiornamenti né rileva errori, non invia messaggi su Telegram ma registra comunque l'esito positivo su **Healthchecks.io**.
- **`healthchecks-heartbeat.timer`**: invia un ping *dead-man's switch* ogni 10 minuti verso Healthchecks.io (URL segreti salvati esclusivamente in `/etc/dns-guardian/healthchecks.conf`, `chmod 600`, mai committati su Git).
- **`guardian-weekly-report.timer`**: ogni **domenica alle 20:00** invia su Telegram un riepilogo consolidato (uptime, query DNS, percentuale blocco, stato disco/RAM/temperatura).

---

## 5. Stato Stack Multimediale (On-Demand)

I servizi multimediali (`jellyfin`, `plexmediaserver`, `smbd`, `nmbd`, `transmission-daemon`) e le relative automazioni sono attualmente **stoppati e disabilitati** (`systemctl disable --now`) per minimizzare consumi e superficie d'attacco, mantenendo intatte configurazioni (`multimedia/`) e regole UFW per eventuale riattivazione manuale on-demand.
