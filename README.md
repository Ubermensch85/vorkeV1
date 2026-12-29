# Vorke V1 Plus — Home Server Configuration & Infrastructure Backup

Repository di backup e documentazione completa della configurazione del server domestico **Vorke V1 Plus** (Debian GNU/Linux 13 Trixie / Kernel 6.12).

---

## 📑 Indice

1. [Panoramica dell'Infrastruttura](#panoramica-dellinfrastruttura)
2. [Struttura del Repository](#struttura-del-repository)
3. [Componenti Principali](#componenti-principali)
   - [Hardware, BIOS & Boot Headless](#1-hardware-bios--boot-headless)
   - [Catena DNS (Pi-hole + dnsproxy)](#2-catena-dns-pi-hole--dnsproxy)
   - [Ottimizzazioni Kernel, Rete e Tailscale](#3-ottimizzazioni-kernel-rete-e-tailscale)
   - [Automazioni & Media Server](#4-automazioni--media-server)
   - [Bot Telegram & Monitoraggio](#5-bot-telegram--monitoraggio)
   - [Estensione Wi-Fi 5 GHz (GL.iNet Flint)](#6-estensione-wi-fi-5-ghz-glinet-flint)
4. [Documentazione Dettagliata](#documentazione-dettagliata)
5. [Sicurezza e Gestione Segreti](#sicurezza-e-gestione-segreti)

---

## Panoramica dell'Infrastruttura

- **Device:** Vorke V1 Plus (Intel Celeron J3455 4 Cores, 4GB RAM, SSD)
- **Ruolo:** DNS Sinkhole con DoH HTTP/2 (TLS 1.3), Nodo Tailscale Exit Node, sincronizzazione oraria NTS, monitoraggio proattivo (Telegram + Healthchecks.io) e stack multimediale on-demand.
- **Rete:** LAN Ethernet Gigabit + Tailscale WireGuard Overlay Network + Extender 5 GHz GL.iNet Flint.

---

## Struttura del Repository

```
vorkeV1/
├── README.md                           # Documentazione principale
├── .env.example                        # Template per variabili e token di autenticazione
├── .gitignore                          # Esclusione log, file temporanei e segreti
├── docs/                               # Guide tecniche di dettaglio
│   ├── ARCHITECTURE.md                 # Diagramma flussi, porte e matrici servizi
│   ├── BIOS_OPTIMIZATION.md            # Guida completa ai parametri BIOS AMI Aptio 5.12
│   ├── HARDWARE_AND_BOOT.md            # Workaround batteria CMOS e controllo ventola
│   ├── DNS_AND_NETWORK.md              # Configurazione Pi-hole v6, dnsproxy, Chrony NTS e sysctl
│   ├── AUTOMATIONS_AND_SERVICES.md     # Monitoraggio, Safe Reboot, cleaner symlink, bot
│   └── DISASTER_RECOVERY.md            # Procedura step-by-step per ripristino da zero
├── flint-extender/                     # Configurazione extender Wi-Fi 5 GHz GL.iNet Flint (GL-AX1800)
│   ├── README.md                       # Architettura L2 relayd, parametri radio e guida ripristino
│   └── setup-flint-extender.sh         # Script idempotente di configurazione via SSH dal Vorke
├── hardware-boot/                      # File di configurazione hardware e firmware
│   ├── cmos-safe.cfg                   # Parametri GRUB sicuri (clocksource=tsc, zswap zstd)
│   ├── fan-control.sh                  # Demone di regolazione ventola con isteresi
│   ├── fan-control.service             # Servizio systemd per la ventola
│   ├── fstab.backup                    # Snapshot fstab (UUID e opzioni mount SSD)
│   ├── interfaces                      # Configurazione rete /etc/network/interfaces
│   ├── i915.conf                       # Opzioni modulo Intel i915 (GuC/HuC e DC)
│   └── blacklist-iwlwifi.conf          # Disattivazione scheda radio Wi-Fi non utilizzata
├── system-tuning/                      # Tuning delle prestazioni e sicurezza di sistema
│   ├── 99guardian-local                # Drop-in APT non interattivo per manutenzione notturna
│   ├── 99-network-performance.conf     # Sysctl BBR, buffer socket e sicurezza TCP/UDP
│   ├── 99-nts.conf                     # Chrony 100% NTS-only (RFC 8915)
│   ├── 99-ssd.conf                     # Swappiness ridotta per longevità SSD
│   ├── 99-sshd-hardening.conf          # Hardening SSH (root disabilitato, cifrari moderni)
│   ├── before.rules.backup             # Regole UFW extra (IGMP accept + TCP MSS clamping)
│   ├── ethtool-gro.service             # Ottimizzazione UDP GRO per throughput Tailscale
│   └── ufw-setup.sh                    # Configurazione firewall UFW restrittivo
├── dns-stack/                          # Resilienza, risoluzione DNS e monitoraggio
│   ├── pihole/                         # Export e documentazione liste/regole Pi-hole v6
│   │   ├── adlists.csv                 # Export delle adlist attive (HaGeZi)
│   │   ├── domainlist.csv              # Export delle regole personalizzate
│   │   └── pihole-lists.md             # Documentazione liste, eccezioni e storico fix
│   ├── config.yaml                     # File di configurazione AdGuard dnsproxy (DoH HTTP/2 TLS 1.3)
│   ├── dnsproxy.service                # Unit systemd hardened per AdGuard dnsproxy
│   ├── dns-watchdog.sh                 # Monitoraggio continuo e ripristino automatico DNS
│   ├── dns-watchdog.service            # Unit servizio watchdog
│   ├── dns-watchdog.timer              # Timer watchdog (esecuzione ogni 2 minuti)
│   ├── guardian-update.sh              # Manutenzione notturna (APT, Pi-hole, dnsproxy, Safe Reboot)
│   ├── guardian-update.service         # Unit manutenzione notturna
│   ├── guardian-update.timer           # Timer manutenzione notturna
│   ├── guardian-weekly-report.service  # Report settimanale Telegram (domenica 20:00)
│   ├── guardian-weekly-report.timer    # Timer report settimanale
│   ├── guardian-notify.sh              # Dispatcher notifiche Telegram + Healthchecks.io
│   ├── healthchecks.conf.example       # Template URL ping Healthchecks.io (segreto solo locale)
│   ├── healthchecks-heartbeat.service  # Ping heartbeat Healthchecks.io
│   ├── healthchecks-heartbeat.timer    # Timer heartbeat (ogni 10 minuti)
│   ├── install-guardian.sh             # Script di installazione dell'intero stack guardian
│   ├── set-telegram.sh                 # Configurazione interattiva credenziali Telegram
│   ├── update-dnsproxy.sh              # Script manuale aggiornamento dnsproxy
│   └── verify.sh                       # Suite diagnostica per validare DoH HTTP/2 e DNSSEC
├── automation-maintenance/             # Script operativi e di manutenzione
│   ├── update-system.sh                # Aggiornamento automatizzato Debian + Pi-hole
│   ├── setup-updates.sh                # Installazione cron/script di manutenzione
│   ├── symlink-cleaner.py              # Demone rimozione symlink orfani per film/serie
│   ├── symlink-cleaner.service         # Servizio systemd symlink-cleaner
│   ├── fix-dpkg-maintainer.py          # Correzione metadati pacchetti deb per APT
│   └── mount.sh                        # Auto-mount periferiche rimovibili USB
├── services-bot/                       # Monitoraggio remoto e gestione multimediale
│   ├── my_bot.py                       # Bot Telegram interattivo (status, pihole, tailscale)
│   ├── telegram-bot.service            # Unit systemd per my_bot.py
│   ├── telegram-send                   # Utility CLI per invio notifiche via curl
│   ├── daily-report.sh                 # Generatore report formattato con emoji e metriche
│   ├── torrent-done.sh                 # Hook notifica download completato
│   ├── torrent-sort.py                 # Smistatore intelligente film/serie e refresh Plex
│   ├── addtrackers.sh                  # Aggiunta tracker pubblici ai torrent Transmission
│   └── mariachiara.service             # Servizio systemd per bot aggiuntivo
├── multimedia/                         # Configurazioni servizi multimediali (on-demand, stop/disabled)
│   ├── jellyfin/
│   │   ├── encoding.xml                # Accelerazione hardware VA-API (Intel Celeron J3455) e throttling
│   │   └── network.xml                 # Subnet locali LAN + Tailscale
│   ├── samba/
│   │   └── smb.conf                    # Samba SMB3 cifrato, senza NetBIOS, con moduli Apple
│   └── transmission/
│       └── settings.json               # Configurazione Transmission (porta fissa 51413, encryption=2, umask 002)
└── user-config/
    └── zshrc                           # Configurazione shell ZSH e alias di sistema
```

---

## Componenti Principali

### 1. Hardware, BIOS & Boot Headless
La batteria tampone CMOS è stata sostituita e il BIOS AMI Aptio 5.12 è stato ottimizzato ([`docs/BIOS_OPTIMIZATION.md`](docs/BIOS_OPTIMIZATION.md)) con riaccensione automatica dopo blackout (`State After G3 = S0 State`), periferiche inutilizzate disabilitate (HD-Audio, eMMC, HPET) e VT-d attivo. Lato Linux, `cmos-safe.cfg` mantiene `clocksource=tsc`, `iommu=pt`, `zswap` con `zstd` e console testuale GRUB, mentre `fan-control.sh` gestisce l'accensione della ventola solo quando la CPU supera i 55°C, spegnendola al di sotto dei 45°C.

### 2. Catena DNS (Pi-hole + dnsproxy)
- **Porta 53:** Pi-hole v6 riceve il traffico DNS locale e Tailscale, applica le liste Gravity e inoltra a `127.0.0.1:5353`.
- **Liste e Regole Pi-hole ([`dns-stack/pihole/pihole-lists.md`](dns-stack/pihole/pihole-lists.md)):** Utilizza **HaGeZi Multi PRO** + **HaGeZi TIF Medium** in formato Adblock nativo, con eccezioni documentate (tra cui il fix CNAME `cdnb.mediasetinfinity.mediaset.it` per Mediaset Infinity) esportate in `adlists.csv` e `domainlist.csv`.
- **Porta 5353:** AdGuard `dnsproxy` inoltra le richieste via **DoH HTTP/2 su TLS 1.3** verso **Quad9** (`9.9.9.9` / `149.112.112.112`) con fallback su **Cloudflare Security** (`1.1.1.2` / `1.0.0.2`), cache ottimistica da 16 MB e validazione DNSSEC attiva.
- **DNS Guardian & Chrony NTS:** `dns-watchdog.timer` verifica la risoluzione ogni 2 minuti; `guardian-update.timer` esegue la manutenzione notturna completa con **Safe Reboot** controllato; `chrony` mantiene l'orologio sincronizzato in modalità **100% NTS-only** (RFC 8915).

### 3. Ottimizzazioni Kernel, Rete e Tailscale
- **BBR & Fair Queueing:** Attivato l'algoritmo di controllo della congestione BBR di Google.
- **Buffer di Rete:** Buffer rmem/wmem aumentati a 32MB per gestire flussi UDP veloci (WireGuard/Tailscale).
- **Tailscale GRO & MSS Clamping:** Abilitato `rx-udp-gro-forwarding` su `enp1s0` e `TCPMSS --clamp-mss-to-pmtu` in UFW per prestazioni ottimali su FTTH PPPoE (MTU 1492).

### 4. Automazioni & Media Server (On-Demand)
- I servizi multimediali (`jellyfin`, `plexmediaserver`, `smbd`, `nmbd`, `transmission-daemon`) sono configurati ma mantenuti **stoppati e disabilitati** per ridurre superficie d'attacco e consumi, pronti all'avvio manuale on-demand (regole UFW preservate).
- **Torrent sorting & Symlink cleaner:** `torrent-sort.py` e `symlink-cleaner.py` automatizzano l'organizzazione di film/serie e la pulizia dei link orfani quando lo stack è attivo.

### 5. Bot Telegram & Monitoraggio Armonizzato
- **Healthchecks.io (dead-man's switch):** `healthchecks-heartbeat.timer` invia un ping ogni 10 minuti; `guardian-update.sh` invia l'esito della manutenzione notturna.
- **Telegram a basso rumore:** Le notti senza modifiche (*no-op*) restano silenziose su Telegram (notifica solo in caso di aggiornamenti, errori o Safe Reboot); ogni **domenica alle 20:00** `guardian-weekly-report.timer` invia il riepilogo settimanale.
- **Bot diagnostico:** `/status`, `/pihole`, `/tailscale`, `/torrent`, `/reboot` con accesso limitato all'ID Telegram autorizzato.

### 6. Estensione Wi-Fi 5 GHz (GL.iNet Flint)
- Configurazione completa del **GL.iNet Flint (GL-AX1800, 1ª Gen)** come extender L2 trasparente (`relayd`, nessun doppio NAT, 5 GHz esclusivo Ch 48 `HE80`, `21 dBm`, `he_bss_color=16`, `packet_steering=1`, DNS esclusivo su Pi-hole): vedi [**`flint-extender/README.md`**](flint-extender/README.md) e lo script idempotente [`flint-extender/setup-flint-extender.sh`](flint-extender/setup-flint-extender.sh).

---

## Documentazione Dettagliata

Per approfondire ciascun sottosistema, consultare i documenti dedicati:
- [Architettura del Sistema e Flussi di Rete](docs/ARCHITECTURE.md)
- [Ottimizzazione BIOS/UEFI (AMI Aptio 5.12)](docs/BIOS_OPTIMIZATION.md)
- [Hardware, BIOS e Workaround CMOS](docs/HARDWARE_AND_BOOT.md)
- [Stack DNS, dnsproxy, Chrony NTS e Sysctl](docs/DNS_AND_NETWORK.md)
- [Automazioni, Monitoraggio e Servizi di Background](docs/AUTOMATIONS_AND_SERVICES.md)
- [Estensione Wi-Fi 5 GHz — GL.iNet Flint (GL-AX1800)](flint-extender/README.md)
- [Procedura Completa di Disaster Recovery](docs/DISASTER_RECOVERY.md)

---

## Sicurezza e Gestione Segreti

Tutti i file tracciati in questo repository sono ripuliti da informazioni sensibili (token bot Telegram, URL/UUID Healthchecks.io, password Transmission, token Plex).
Per rendere operativo l'ambiente dopo il ripristino:
1. Copiare `.env.example` in `/etc/vorke/vorke.env` e `/etc/dns-guardian/telegram.conf`.
2. Copiare `dns-stack/healthchecks.conf.example` in `/etc/dns-guardian/healthchecks.conf`.
3. Impostare i permessi restrittivi: `sudo chmod 600 /etc/dns-guardian/telegram.conf /etc/dns-guardian/healthchecks.conf`.
4. Inserire i token, gli ID chat e gli URL di ping corretti.
