# Ottimizzazione BIOS/UEFI — Vorke V1 Plus (Home Server Headless)

Guida completa ai parametri BIOS consigliati per il **Vorke V1 Plus** utilizzato come home server Linux headless 24/7 (Debian 13 Trixie, Pi-hole + `dnsproxy`, Tailscale, servizi multimediali con VA-API).

> **Verifica firmware:** Tutti i percorsi, i nomi esatti delle voci e i valori di default riportati in questa guida sono stati verificati direttamente dall'estrazione HII/IFR del BIOS installato su questa macchina:
> - **Dispositivo:** Vorke V1 Plus (Intel Celeron J3455 – Apollo Lake)
> - **Firmware:** American Megatrends Inc. (AMI Aptio V) **5.12** — build **09/08/2017**
> - **Storage rilevato:** 2× SSD SATA (`sda` FORESEE 64GB su Port 0, `sdb` SATA3 60GB su Port 1)

---

> [!WARNING]
> **Nota critica sulla batteria CMOS (CR2032):**
> Come documentato in [HARDWARE_AND_BOOT.md](HARDWARE_AND_BOOT.md), se la batteria tampone CMOS è scarica o scollegata, **al venir meno della corrente elettrica le impostazioni BIOS — inclusa `State After G3` — possono resettarsi ai valori di fabbrica (`S5 State`)**.
> Prima di fare affidamento sulla riaccensione automatica dopo blackout, assicurati che la batteria tampone sia carica/sostituita.

---

## 1. Accesso al BIOS e Salvataggio

- **Entrare nel BIOS:** collega monitor e tastiera USB, accendi o riavvia il Mini PC e premi ripetutamente **`Canc` (`Del`)** oppure **`F7`** → **`Enter Setup`**.
- **Salvare le modifiche:** premi **`F4`** (oppure vai nella scheda **`Save & Exit`** → **`Save Changes and Reset`**) e conferma con **Yes**.

---

## 1.5 Checklist Immediata Dopo Sostituzione Batteria CMOS

Quando sostituisci la batteria tampone CR2032, **il BIOS si resetta completamente ai valori di fabbrica**. Al primo avvio con monitor e tastiera, controlla subito queste voci critiche (che potrebbero bloccare l'avvio, la rete DNSSEC o la gestione termica se lasciate resettate):

| Percorso nel BIOS | Voce che si resetta | Cosa impostare subito | Perché è critica al primo avvio |
| :--- | :--- | :--- | :--- |
| `Main` | **System Date** / **System Time** | **Data e ora correnti (UTC o locale)** | Una data resettata al 2017 fa fallire certificati TLS e validazione **DNSSEC** (`dnsproxy`/Pi-hole) finché NTP non sincronizza |
| `Boot` | **Boot Option #1** | **`debian`** *(su `SATA3 60GB SSD`)* | Assicura che il sistema avvii subito GRUB/Debian e non altri dispositivi |
| `Security` → `Secure Boot` | **Attempt Secure Boot** | **`Disabled`** | Se il reset lo riattiva, può impedire il boot o il caricamento di driver/moduli |
| `Chipset` → `South Cluster Configuration` → `SATA Drives` | **SATA Mode Selection** | **`AHCI`** | Indispensabile per rilevare correttamente i due SSD SATA su Linux |
| `Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration` | **State After G3** | **`S0 State`** | Al reset torna sempre al default **`S5 State`** (spento dopo blackout) |
| `Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration` | **Wake On Lan** | **`Enable`** | Verifica che resti attivo per accensione remota da LAN |
| `Chipset` → `Uncore Configuration` | **Integrated Graphics Device** / **DVMT Pre-Allocated** | **`Enable`** / **`64M`** | Necessario per console video e accelerazione VA-API (`i915` / Jellyfin) |
| `Advanced` → `Thermal` | **DPTF** / **FAN Device** | **`Enable`** / **`Enabled`** | Necessario affinché `fan-control.sh` continui a pilotare la ventola |
| `Advanced` → `CPU Configuration` | **Intel Virtualization Technology** / **EIST** / **C-States** | **`Enabled`** | Verifica che virtualizzazione e risparmio energetico CPU restino attivi |

> Dopo aver verificato queste voci critiche, applica nella stessa sessione BIOS anche tutte le ottimizzazioni della **Checklist Rapida** qui sotto (che dopo un reset CMOS tornano tutte ai rispettivi valori di default).

---

## 2. Checklist Rapida (Modifiche Principali)

Tabella sintetica delle modifiche realmente utili da applicare rispetto ai valori di default:

| Priorità | Percorso esatto nel BIOS | Voce | Default | Valore Consigliato | Motivo |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Alta** | `Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration` | **State After G3** | `S5 State` | **`S0 State`** | Riaccensione automatica al ritorno della corrente |
| **Alta** | `Chipset` → `South Cluster Configuration` → `SATA Drives` → `Port 0` | **SATA Device Type** | `Hard Disk Drive` | **`Solid State Drive`** | `sda` (FORESEE 64GB) è un SSD, non un HDD |
| **Alta** | `Chipset` → `South Cluster Configuration` → `SATA Drives` | **Aggressive LPM Support** | `Enabled` | **`Disabled`** | Previene latenze/freeze I/O su SSD SATA 24/7 |
| **Media** | `Chipset` → `South Cluster Configuration` → `HD-Audio Configuration` | **HD-Audio Support** | `Enable` | **`Disable`** | Server headless senza audio locale/HDMI |
| **Media** | `Chipset` → `South Cluster Configuration` → `SCC Configuration` | **SCC eMMC Support (D28:F0)** | `Enable` | **`Disable`** | Controller eMMC inutilizzato (`00:1c.0`) |
| **Media** | `Advanced` → `ACPI Settings` | **ACPI Sleep State** | `S3` | **`Suspend Disabled`** | Impedisce sospensioni accidentali sul server |
| **Media** | `Advanced` → `ACPI Settings` | **Enable Hibernation** | Attivo | **Disabilitato** | Disattiva stato S4 inutile su server 24/7 |
| **Media** | `Advanced` → `Network Stack Configuration` | **Network Stack** | `Disabled` | **`Disabled`** | Evita tentativi di boot PXE/HTTP |
| **Media** | `Advanced` → `System Component` | **PS2 Keyboard and Mouse** | `Auto` | **`Disable`** | Il Vorke V1 Plus non ha porte PS/2 |
| **Bassa** | `Boot` | **Fast Boot** | `Disable` | **`Disable`** | Inizializzazione completa USB/SATA per recovery |
| **Bassa** | `Boot` | **Quiet Boot** | Attivo | **Disabilitato** | Mostra diagnostica POST quando colleghi un monitor |
| **Bassa** | `Boot` | **Setup Prompt Timeout** | `1` | **`3`** | Tempo comodo per premere `Canc`/`F7` all'avvio |
| **Opzionale** | `Advanced` → `CPU Configuration` | **VT-d** | `Disabled` | **`Enabled`** | Abilita IOMMU/DMA remapping |
| **Opzionale** | `Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration` | **High Precision Timer** | `Enable` | **`Disable`** | Coerente con `clocksource=tsc` in `cmos-safe.cfg` |
| **Opzionale** | `Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration` | **BIOS Lock** | `Disabled` | **`Enabled`** | Protegge la flash SPI da scritture non autorizzate da OS |

---

## 3. Dettaglio delle Sezioni

### 3.1 Affidabilità & Gestione Alimentazione (Headless 24/7)

- **`Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration`**
  - **`State After G3`** → **`S0 State`** *(default: `S5 State`)*
    Fa riaccendere automaticamente il Vorke V1 Plus appena torna l'alimentazione elettrica dopo un blackout, senza dover premere il tasto fisico.
  - **`Wake On Lan`** → **`Enable`** *(default: `Enable`)*
    Verifica che resti attivo: permette di riaccendere il server via Magic Packet dalla LAN in caso di spegnimento manuale.
  - **`High Precision Timer`** → **`Disable`** *(default: `Enable` — opzionale)*
    In `cmos-safe.cfg` GRUB forza già `clocksource=tsc` per evitare instabilità legate a HPET. Disabilitarlo anche a livello BIOS elimina il timer a monte.

- **`Advanced` → `ACPI Settings`**
  - **`ACPI Sleep State`** → **`Suspend Disabled`**
    Impedisce al sistema di entrare in sospensione S1/S3.
  - **`Enable Hibernation`** → **Disabilitato** *(deselezionato)*
    Disattiva il supporto all'ibernazione (S4).

---

### 3.2 Disabilitazione Periferiche Inutilizzate

Riduce il numero di dispositivi PCI esposti al kernel, elimina interrupt superflui e migliora i consumi in idle:

- **`Chipset` → `South Cluster Configuration` → `HD-Audio Configuration`**
  - **`HD-Audio Support`** → **`Disable`** *(default: `Enable`)*
    Disattiva il controller audio integrato (`00:0e.0`), non utilizzato in configurazione headless.

- **`Chipset` → `South Cluster Configuration` → `SCC Configuration`**
  - **`SCC eMMC Support (D28:F0)`** → **`Disable`** *(default: `Enable`)*
    Disattiva il controller eMMC (`00:1c.0`), inutilizzato perché il sistema utilizza i due SSD SATA.
  - **`SCC SD Card Support (D27:F0)`** → **`Disable`** *(default: `Disable`)*
    Conferma che resti disabilitato se non usi lo slot microSD.

- **`Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration`**
  - **`Bluetooth Device`** → **`Disabled`** *(default: `Disabled`)*
    Conferma che resti disabilitato.

- **`Advanced` → `Network Stack Configuration`**
  - **`Network Stack`** → **`Disabled`**
    Disattiva lo stack di rete UEFI (PXE/HTTP Boot), evitando ritardi in fase di avvio.

- **`Advanced` → `System Component`**
  - **`PS2 Keyboard and Mouse`** → **`Disable`** *(default: `Auto`)*
    Evita il probing di porte PS/2 fisicamente assenti.

---

### 3.3 Storage SSD (Controller SATA)

Percorso: **`Chipset` → `South Cluster Configuration` → `SATA Drives`**

- **`Chipset SATA`** → **`Enable`** *(default: `Enable`)*
- **`SATA Mode Selection`** → **`AHCI`** *(default: `AHCI`)* — indispensabile per TRIM e NCQ su Linux.
- **`Aggressive LPM Support`** → **`Disabled`** *(default: `Enabled`)* — evita possibili lag o timeout I/O di alcuni SSD SATA economici in funzionamento continuo 24/7.
- **`Port 0` → `SATA Device Type`** → **`Solid State Drive`** *(default: `Hard Disk Drive`)* — corrisponde a `sda` (`FORESEE 64GB SSD`).
- **`Port 1` → `SATA Device Type`** → **`Solid State Drive`** *(default: `Solid State Drive`)* — corrisponde a `sdb` (`SATA3 60GB SSD`).

---

### 3.4 CPU, Risparmio Energetico & Virtualizzazione (Celeron J3455)

- **`Advanced` → `CPU Configuration` → `CPU Power Management Configuration`**
  - **`EIST`** → **`Enabled`** *(default: `Enabled`)* — scaling dinamico della frequenza (Intel SpeedStep).
  - **`Turbo Mode`** → **`Enabled`** *(default: `Enabled`)* — consente il burst a 2.30 GHz sui carichi di picco.
  - **`C-States`** → **`Enabled`** *(default: `Enabled`)* — risparmio energetico in idle; aiuta a mantenere basse le temperature e la ventola spenta con `fan-control.sh`.
  - **`Enhanced C-states`** → **`Enabled`** *(default: `Enabled`)* — abilita C1E.
  - **`Power Limit 1 Power`** → **`Auto`** *(default: `Auto`)* — rispetta il TDP di fabbrica del J3455 (10 W).

- **`Advanced` → `CPU Configuration`**
  - **`Intel Virtualization Technology`** → **`Enabled`** *(default: `Enabled`)*
  - **`VT-d`** → **`Enabled`** *(default: `Disabled` — opzionale)* — abilita IOMMU/DMA remapping su Linux.
  - **`Thermal Monitor`** → **`Enabled`** *(default: `Enabled`)* — protezione termica hardware.
  - **`Bi-directional PROCHOT`** → **`Enabled`** *(default: `Enabled`)* — protezione termica attiva.

---

### 3.5 Grafica Integrata & RAM (Intel HD 500 — 4 GB DDR3L)

Percorso: **`Chipset` → `Uncore Configuration`**

- **`Integrated Graphics Device`** → **`Enable`** *(default: `Enable`)*
  **Non disabilitare:** è necessaria sia per il video locale in caso di manutenzione sia per l'accelerazione hardware VA-API / QuickSync (`i915` + GuC/HuC) usata da Jellyfin.
- **`DVMT Pre-Allocated`** → **`64M`** *(default: `64M`)*
  Mantieni il valore minimo per non sottrarre memoria ai 4 GB di RAM di sistema; Linux alloca dinamicamente la memoria video aggiuntiva solo quando serve.
- **`RC6(Render Standby)`** → **`Enable`** *(default: `Enable`)*
  Abilita il risparmio energetico della iGPU quando inattiva.

---

### 3.6 Boot & Sicurezza

- **`Boot`**
  - **`Fast Boot`** → **`Disable`** — garantisce il rilevamento completo di tastiere/dischi USB e l'accesso affidabile a BIOS e GRUB.
  - **`Quiet Boot`** → **Disabilitato** — mostra i messaggi POST invece del logo statico.
  - **`Setup Prompt Timeout`** → **`3`** (secondi) — finestra comoda per premere `Canc` o `F7`.

- **`Security` → `Secure Boot`**
  - **`Attempt Secure Boot`** → **`Disabled`** — mantiene piena compatibilità con il setup Linux attuale.

- **`Chipset` → `South Cluster Configuration` → `Miscellaneous Configuration`**
  - **`BIOS Lock`** → **`Enabled`** *(default: `Disabled` — opzionale)* — abilita la protezione SMM contro scritture non autorizzate sulla flash SPI da OS (la lettura tramite `flashrom` resta comunque possibile).

---

## 4. Impostazioni da NON Modificare

> [!CAUTION]
> Alcune voci di questo BIOS AMI Aptio V per Apollo Lake possono causare mancato avvio, perdita delle periferiche o regressioni su Linux se alterate:

- **`Chipset` → `South Bridge` → `OS Selection`**: **lasciare su `Windows`** (default). Impostarlo su `Intel Linux` su questi firmware Apollo Lake altera le tabelle ACPI e può rompere periferiche PCI/USB o il driver `i915` sui kernel Linux moderni.
- **`Advanced` → `Thermal` (`DPTF`, `FAN Device`)**: **lasciare su `Enabled`**. Lo script `fan-control.sh` controlla la ventola tramite il cooling device ACPI (`/sys/class/thermal/cooling_device5/cur_state`) esposto dal firmware.
- **`Chipset` → `South Cluster Configuration` → `USB Configuration` → `xHCI Mode`**: **NON disabilitare**, altrimenti si perde completamente il supporto USB (tastiera inclusa) anche nel BIOS.
- **`Chipset` → `South Cluster Configuration` → `PCI Express Configuration` (`Root Port 1..6`)**: evitare di disabilitare manualmente le Root Port PCIe se non si è certi della mappatura (la scheda Ethernet Gigabit Realtek è su `00:13.0`, il Wi-Fi Intel 3165 è su `00:13.1` ma è già disattivato in sicurezza via `blacklist-iwlwifi.conf`).
- **`Advanced` → `Security Configuration` (`TXE HMRFPO`, `TXE EOP Message`)**: **non modificare**.

---

## 5. Verifica Post-Modifica

### Test riaccensione automatica (State After G3)
1. Dopo aver salvato con **`F4`**, lascia avviare normalmente Debian.
2. Esegui uno spegnimento pulito (`sudo poweroff`) oppure simula un'interruzione di corrente.
3. Scollega il cavo di alimentazione per **15–30 secondi** (per scaricare i condensatori).
4. Ricollega l'alimentazione: il Vorke V1 Plus deve accendersi da solo senza premere il tasto Power.

### Verifica da Linux dopo il riavvio
```bash
# Verifica che HD-Audio (00:0e.0) ed eMMC (00:1c.0) non siano più esposti
lspci -nn

# Verifica clocksource attivo (deve essere tsc)
cat /sys/devices/system/clocksource/clocksource0/current_clocksource

# Verifica che la ventola continui a essere gestita da fan-control
systemctl status fan-control.service
```
