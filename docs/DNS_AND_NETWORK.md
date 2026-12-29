# Stack DNS e Ottimizzazione di Rete

## 1. Architettura della Catena DNS

La catena DNS combina la protezione di **Pi-hole v6** con le performance di **dnsproxy (AdGuard)**:

1. **Pi-hole (porta 53)**:
   - Riceve le richieste DNS da tutti i dispositivi della rete domestica e dai nodi Tailscale (`listeningMode = "ALL"`).
   - Filtra telemetria, pubblicità, tracker e domini malevoli (blocklist HaGeZi Multi Pro + TIF Medium e regole personalizzate esportate in `dns-stack/pihole/adlists.csv` e `dns-stack/pihole/domainlist.csv`, documentate in [`dns-stack/pihole/pihole-lists.md`](../dns-stack/pihole/pihole-lists.md)).
   - Ha come unico upstream `127.0.0.1#5353` e usa **Conditional Forwarding** (`revServers = [ "true,192.168.0.0/24,192.168.0.1" ]`) per risolvere i nomi host LAN tramite il router.

2. **dnsproxy (porta 5353 — configurazione YAML `/etc/dnsproxy/config.yaml`)**:
   - Risolve le query non bloccate inoltrandole in parallelo verso gli endpoint **Quad9 DoH HTTP/2 su TLS 1.3** (100% privacy Quad9, filtraggio malware, `http3: false` per eliminare i timeout QUIC/UDP su FTTH, `tls-min-version: 1.3`, `timeout: 3s`):
     - `https://9.9.9.9/dns-query` (Quad9 primario Malware-blocking DoH HTTP/2)
     - `https://149.112.112.112/dns-query` (Quad9 secondario Malware-blocking DoH HTTP/2)
     - Bootstrap esplicito (`9.9.9.9`, `149.112.112.112`, `1.1.1.2`, `1.0.0.2`) e fallback di emergenza su **Cloudflare Security** via DoH HTTP/2 (`https://1.1.1.2/dns-query`, `https://1.0.0.2/dns-query`).
   - Valida la catena crittografica DNSSEC.
   - Implementa cache ottimistica da **16 MB** (`optimistic-answer-ttl: 60s`, `optimistic-max-age: 24h`) per servire risposte sub-millisecondo.
   - Isolato via systemd con `DynamicUser=yes`, `ProtectSystem=strict`, `MemoryDenyWriteExecute=yes`, `RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX` e `SystemCallArchitectures=native`.

---

## 2. DNS Guardian (Watchdog & Updater)

Lo stack include una suite di resilienza automatica contenuta in `dns-stack/`:

- **`dns-watchdog.sh`** (eseguito dal timer `dns-watchdog.timer` ogni 2 minuti):
  - Testa la risoluzione DNS locale sia su Pi-hole (porta 53) sia su dnsproxy (porta 5353).
  - Se un servizio non risponde, tenta il riavvio selettivo via systemd.
  - Invia notifica immediata su Telegram in caso di degradazione o ripristino del servizio.

- **`guardian-update.sh`** (eseguito da `guardian-update.timer`):
  - Interroga le release GitHub di AdguardTeam/dnsproxy.
  - Se è disponibile un aggiornamento binario, effettua il download, verifica l'integrità e riavvia `dnsproxy.service` in modo trasparente.

- **`verify.sh`**:
  - Script diagnostico interattivo per validare la connettività upstream, la risoluzione DoH HTTP/2 TLS 1.3, il blocco Pi-hole e il corretto fallimento dei domini DNSSEC non validi (`dnssec-failed.org`).

---

## 3. Ottimizzazione Rete Kernel (`99-network-performance.conf`)

Configurazione avanzata del kernel Linux per carichi FTTH ad alta velocità e tunnel Tailscale (WireGuard):

```ini
# Algoritmo di congestione BBR + Fair Queueing
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# Buffer socket dimensionati per 4GB RAM + flussi UDP QUIC/WireGuard
net.core.rmem_max = 33554432
net.core.wmem_max = 33554432
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.ipv4.tcp_rmem = 4096 131072 33554432
net.ipv4.tcp_wmem = 4096 131072 33554432
net.ipv4.udp_rmem_min = 16384
net.ipv4.udp_wmem_min = 16384

# Coda pacchetti e backlog per burst di traffico
net.core.netdev_max_backlog = 16384
net.core.somaxconn = 4096
net.ipv4.tcp_max_syn_backlog = 4096

# TCP Fast Open (Client + Server) & Scaling
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_window_scaling = 1
net.ipv4.tcp_timestamps = 1
net.ipv4.tcp_sack = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_mtu_probing = 1

# Protezioni di rete & compatibilità routing Tailscale
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_rfc1337 = 1
```

---

## 4. Tailscale UDP GRO Offloading (`ethtool-gro.service`)

Tailscale raccomanda l'attivazione dell'UDP Generic Receive Offloading (GRO) e dell'UDP forwarding sull'interfaccia fisica per ridurre l'utilizzo della CPU sui trasferimenti ad alto throughput:

```ini
[Service]
Type=oneshot
ExecStart=/sbin/ethtool -K enp1s0 gro on rx-gro-list off rx-udp-gro-forwarding on
RemainAfterExit=yes
```

---

## 5. Firewall UFW (`ufw-setup.sh` & `before.rules`)

La configurazione del firewall applica il principio del minimo privilegio e l'ottimizzazione del routing FTTH:
- Accesso SSH limitato alla sottorete LAN locale e all'interfaccia sicura `tailscale0`.
- Traffico DNS (porta 53 UDP/TCP) autorizzato dalla LAN locale e dai nodi Tailscale.
- Porta WireGuard Tailscale (`41641/udp`) consentita in ingresso anche sull'interfaccia fisica `enp1s0` per accettare connessioni dirette inoltrate dal router.
- Interfaccia web Pi-hole (porta 80/443 e 8080) accessibile solo da indirizzi sicuri.
- Politica predefinita di blocco per tutto il traffico in ingresso non esplicitamente consentito.
- **Accettazione Multicast IGMP** (`/etc/ufw/before.rules`): regola `ACCEPT` per traffico IGMP (`224.0.0.0/4`), azzerando il logging superfluo dei membership query del router.
- **TCP MSS Clamping** (`/etc/ufw/before.rules`): regola `TCPMSS --clamp-mss-to-pmtu` sulla catena `ufw-before-forward` per il traffico subnet/exit-node Tailscale verso linee FTTH PPPoE con MTU a 1492 byte.

---

## 6. Sincronizzazione Oraria Autenticata (`chrony` + NTS — RFC 8915)

`systemd-timesyncd` è stato sostituito con **`chrony`** in modalità **100% NTS-only** (`system-tuning/99-nts.conf`, pool NTP in chiaro disabilitato in `/etc/chrony/chrony.conf`):
- Fonti autenticate via **TLS 1.3 / NTS-KE**: `time.cloudflare.com`, `ptbtime1.ptb.de`, `ptbtime2.ptb.de`, `nts.netnod.se`.
- `minsources 2` (quorum minimo di 2 fonti autenticate) e `ntsdumpdir /var/lib/chrony` (persistenza dei cookie NTS tra i riavvii).
- Protegge l'integrità dell'orologio di sistema da cui dipendono **DNSSEC**, **TLS 1.3** e **WireGuard (Tailscale)**.
