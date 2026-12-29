# Architettura di Sistema — Vorke V1 Plus Home Server

## 1. Panoramica
Questo server opera come nodo domestico centrale per servizi essenziali di rete, sicurezza, caching DNS e automazione multimediale.

- **Hardware:** Vorke V1 Plus (Intel Celeron J3455 Apollo Lake, 4 Cores, 4GB RAM)
- **Sistema Operativo:** Debian GNU/Linux 13 (Trixie), Kernel 6.12+ (x86_64)
- **Rete Primaria:** Ethernet `enp1s0` (DHCP locale LAN)
- **Rete Overlay:** Tailscale VPN (`tailscale0`) con UDP GRO forwarding ottimizzato

---

## 2. Flusso del Traffico DNS e Risoluzione

La risoluzione DNS adotta un'architettura ibrida a doppio livello per unire blocco avanzato della pubblicità e privacy/crittografia ad alta affidabilità tramite **DNS-over-HTTPS (DoH HTTP/2 su TLS 1.3)** con `http3: false` (zero timeout UDP/QUIC su FTTH):

```
[ Client LAN / Tailscale ]
             │
             ▼  (Porta 53 UDP/TCP)
┌───────────────────────────────────────────────┐
│              Pi-hole (FTL v6)                 │
│  - Ad-blocking & Sinkholing (HaGeZi PRO+TIF)  │
│  - Blacklist Gravity locale                   │
│  - Risoluzione nomi host locali (.lan)        │
└───────────────────────┬───────────────────────┘
                        │ Inoltro query pulite
                        │ (127.0.0.1:5353)
                        ▼
┌───────────────────────────────────────────────┐
│             AdGuard dnsproxy                  │
│  - Caching ottimistico (16 MB, TTL 60s/24h)   │
│  - Validazione DNSSEC attiva                  │
│  - Richieste parallele DoH HTTP/2 (TLS 1.3)   │
└───────┬───────────────────────────────┬───────┘
        │ Primario (DoH HTTP/2)         │ Fallback (DoH HTTP/2)
        ▼                               ▼
┌─────────────────────────┐   ┌─────────────────────────┐
│ Quad9 Malware-Blocking  │   │   Cloudflare Security   │
│ 9.9.9.9 / 149.112.112.112│  │    1.1.1.2 / 1.0.0.2    │
└─────────────────────────┘   └─────────────────────────┘
```

---

## 3. Matrice dei Servizi Systemd

| Servizio | Tipo | Stato | Descrizione |
|---|---|---|---|
| `pihole-FTL.service` | Daemon | Attivo | Resolver DNS sinkhole e interfaccia web |
| `dnsproxy.service` | Daemon | Attivo | Proxy DNS crittografato (DoH HTTP/2 TLS 1.3) sulla porta 5353 |
| `chrony.service` | Daemon | Attivo | Sincronizzazione oraria 100% NTS-only (RFC 8915) |
| `tailscaled.service` | Daemon | Attivo | VPN mesh Tailscale (Exit Node & Subnet Router) |
| `dns-watchdog.timer` | Timer (2m) | Attivo | Verifica la risoluzione locale e riavvia `dnsproxy` o `pihole` in caso di hang |
| `guardian-update.timer` | Timer (notte) | Attivo | Manutenzione automatica (APT, Pi-hole, `dnsproxy`) con Safe Reboot controllato |
| `guardian-weekly-report.timer` | Timer (Dom 20:00) | Attivo | Report settimanale riepilogativo su Telegram |
| `healthchecks-heartbeat.timer` | Timer (10m) | Attivo | Ping dead-man's switch verso Healthchecks.io |
| `fan-control.service` | Daemon | Attivo | Regolazione ad isteresi della ventola del Vorke |
| `ethtool-gro.service` | Oneshot (boot) | Attivo | Attiva UDP GRO e forwarding su `enp1s0` per Tailscale |
| `telegram-bot.service` | Daemon | Attivo | Bot interattivo per comandi di diagnostica remota |
| `jellyfin` / `plex` / `smbd` / `transmission` | Daemon | On-demand (disabled) | Stack multimediale stoppato e disabilitato (regole UFW preservate) |
