# GL.iNet Flint (GL-AX1800, 1ª Gen) — Estensione Wi-Fi 5 GHz Mesh-like

Configurazione ottimizzata per utilizzare il **GL.iNet Flint (GL-AX1800)** come **ponte wireless L2 trasparente (Extender Mode)** collegato senza fili al router principale **TP-Link EX820v (`192.168.0.1`)**, mantenendo lo stesso SSID, la stessa password, **zero doppio NAT**, **DNS esclusivo su Pi-hole (`192.168.0.8`)** e roaming fluido simile a un sistema Mesh.

---

## Architettura & Scelte Tecniche

| Parametro | Valore Configurato | Motivazione |
| :--- | :--- | :--- |
| **Modalità Operativa** | **Extender Mode (`relayd` L2)** | Nessun doppio NAT; DHCP disattivato sul Flint; tutti i client ricevono IP dal TP-Link (`192.168.0.x`) e DNS dal Pi-hole (`192.168.0.8`). |
| **IP Gestionale Flint** | **`192.168.0.12`** (`flint.lan`) | Prenotazione DHCP statica su TP-Link EX820v (`92:83:C4:12:7D:03`) + record locale Pi-hole (`flint.lan`), sempre raggiungibile in LAN senza conflitti. |
| **Radio 2.4 GHz** | **Disabilitata** | Coerenza totale con l'architettura 5 GHz-only (zero *band-steering* verso 2.4 GHz congestionata). |
| **Radio 5 GHz (STA + AP)** | **Canale `48`**, **`80 MHz` (`HE80`)** | Allineata al TP-Link EX820v (non-DFS); stesso SSID e `WPA2-PSK [AES]`. |
| **Potenza TX 5 GHz** | **`21 dBm`** (~125 mW) | Bilancia il backhaul in trasmissione verso il TP-Link (`864.8 Mbps` TX, `-58 dBm`) restando sotto il massimo legale EU (`23 dBm`) per mantenere pulito il roaming. |
| **Wi-Fi 6 & CPU** | **`he_bss_color=16`**, **`packet_steering=1`**, **`wds=0`** | Coesistenza co-canale Wi-Fi 6 allineata al TP-Link, distribuzione pacchetti RX (`rps_cpus=f`) sui 4 core Cortex-A53 e rimozione overhead WDS su `relayd`. |
| **Roaming & VoIP** | **`802.11k` + `802.11v` ON**, **`802.11r` OFF**, **`TWT` OFF** | Assistenza al roaming pulita tra AP di marche diverse (TP-Link + GL.iNet) e zero micro-freeze su FaceTime/VoIP. |
| **Servizi Extra** | **Ottimizzati** | AdGuardHome, DDNS, VPN, Guest Wi-Fi e `avahi-daemon` (UDP `5353`) spenti; `kmwan` mantenuto attivo (pilota il LED di stato `gl_led`) ma ripulito dai ping Google/OpenDNS verso soli **`9.9.9.9` e `1.1.1.2`**. |

---

## Posizionamento Ottimale (Regola d'Oro)

> [!IMPORTANT]
> **Non posizionare il Flint nella zona dove il segnale è già assente.**
> Mettilo **a metà strada** tra il TP-Link EX820v e la stanza da coprire, in un punto in cui uno smartphone rileva ancora **almeno 2–3 tacche di 5 GHz** (`-55` / `-65 dBm`) dal TP-Link. Così il link dorsale 5 GHz resta veloce e stabile (300–450 Mbps reali).

---

## Procedura Passo-Passo (Quando Accenderai il Flint)

### 1. Reset di Fabbrica
1. Accendi il GL.iNet Flint e attendi l'avvio completo (~1 minuto).
2. Tieni premuto il tasto **Reset** per **10 secondi** finché il LED non lampeggia velocemente, poi rilascia e attendi il riavvio (~2 minuti).

### 2. Attivazione Modalità Extender (2 minuti via browser)
1. Collegati col PC/smartphone al Wi-Fi di fabbrica del Flint (`GL-AX1800-...`) o via cavo LAN e apri `http://192.168.8.1`.
2. Imposta lingua e password amministratore del Flint.
3. Vai su **Network $\rightarrow$ Network Mode** e seleziona **Extender**.
4. Seleziona la tua rete **5 GHz del TP-Link EX820v**, inserisci la password Wi-Fi attuale e clicca **Apply**.
5. Attendi il riavvio: ora il Flint è connesso alla rete `192.168.0.x` (troverai il suo IP temporaneo nella lista client del TP-Link).

### 3. Applicazione dello Script di Ottimizzazione (dal Vorke via SSH)
Dal server **Vorke**, sostituendo `<IP_TEMPORANEO_FLINT>` con l'IP assegnato al Flint:

```bash
scp ~/vorkeV1/flint-extender/setup-flint-extender.sh root@<IP_TEMPORANEO_FLINT>:/tmp/
ssh root@<IP_TEMPORANEO_FLINT> "sh /tmp/setup-flint-extender.sh"
```

Lo script **legge automaticamente SSID e password** dal collegamento Extender appena creato (nessuna credenziale salvata su GitHub!), disattiva la 2.4 GHz, calibra potenza TX a `21 dBm`, disattiva TWT, attiva `802.11k/v` (`802.11r` OFF) e mantiene il DNS puntato al Pi-hole (`192.168.0.8`).

### 4. Rifinitura Finale (Applicata)
- Prenotazione DHCP statica sul TP-Link EX820v: `92:83:C4:12:7D:03` $\rightarrow$ **`192.168.0.12`** (`flint`).
- Record DNS locale in Pi-hole (`/etc/pihole/pihole.toml`): `192.168.0.12 flint.lan flint flint-extender`.
