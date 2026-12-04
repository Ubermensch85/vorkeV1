# Pi-hole v6 — Liste di Blocco e Regole Personalizzate

Questo documento descrive le adlist e le eccezioni DNS configurate in `/etc/pihole/gravity.db` su **Vorke V1 Plus**.
I dump aggiornati (senza contatori o timestamp volatili) sono esportati nei file:
- [`adlists.csv`](./adlists.csv)
- [`domainlist.csv`](./domainlist.csv)

---

## 1. Adlist Attive (Formato Adblock nativo Pi-hole v6)

Vengono utilizzate esclusivamente **2 liste HaGeZi** in formato `adblock/` (`||domain^`), che copre nativamente anche i sottodomini con minimo impatto su memoria e tempi di aggiornamento:

| Lista | URL | Scopo |
| :--- | :--- | :--- |
| **HaGeZi Multi PRO** | `https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt` | Blocco bilanciato di pubblicità, tracker, telemetria e domini malevoli senza compromettere la navigazione quotidiana. |
| **HaGeZi TIF Medium** | `https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/tif.medium.txt` | Threat Intelligence Feeds (malware, phishing, C2, domini malevoli) a integrazione locale di Quad9 e Cloudflare Security su `dnsproxy`. |

---

## 2. Regole Personalizzate (`domainlist`)

### Exact Allow (`type = 0`)
| Dominio | Motivo |
| :--- | :--- |
| `cdnb.mediasetinfinity.mediaset.it` | **Fix Mediaset Infinity (`PLAYBACK-AV--1000` su iOS)**: il dominio CDN balancer punta via CNAME a `gnsnpaw.com` (NPAW/Youbora), bloccato da HaGeZi Multi PRO tramite deep CNAME inspection. L'eccezione puntuale sblocca lo stream senza aprire `gnsnpaw.com` globalmente. |
| `graph.facebook.com` | API Facebook / login app terze parti. |
| `i.paypal.com` | PayPal (compatibilità app e pagamenti). |
| `c6.paypal.com` | PayPal (compatibilità app e pagamenti). |
| `posteitalianespa.sc.omtrdc.net` | Poste Italiane Adobe Analytics (compatibilità app/sito). |
| `enelspa.sc.omtrdc.net` | Enel Adobe Analytics (compatibilità app/sito). |
| `smetrics.enelenergia.it` | Enel Energia metriche (compatibilità app/sito). |
| `webanalytics.regione.umbria.it` | Analytics portale Regione Umbria. |
| `log.tailscale.com` | Tailscale telemetria/logging client. |
| `firebaseinstallations.googleapis.com` | Firebase Installations (funzionamento app/notifiche). |
| `firebase-settings.crashlytics.com` | Firebase Crashlytics (configurazione app). |
| `crashlyticsreports-pa.googleapis.com` | Firebase Crashlytics (invio report). |
| `firebaselogging-pa.googleapis.com` | Firebase Logging (telemetria app). |
| `dpm.demdex.net` | Adobe Audience Manager (eccezione mirata su `demdex.net`). |
| `adobedc.demdex.net` | Adobe Experience Cloud (eccezione mirata su `demdex.net`). |
| `gslb-2.demdex.net` | Adobe Audience Manager GSLB (eccezione mirata su `demdex.net`). |
| `fraud-api.dyneti.com` | Dyneti antifrode pagamenti/carte. |
| `geolocation.onetrust.com` | OneTrust geolocalizzazione banner cookie. |
| `privacyportal-de.onetrust.com` | OneTrust portale consenso privacy. |
| `sentry.io` | Sentry error tracking (compatibilità app/siti). |

### Exact Deny (`type = 1`)
| Dominio | Motivo |
| :--- | :--- |
| `bamgrid.com` | Blocco telemetria/endpoint Disney+ (BAMTech). |
| `merino.services.mozilla.com` | Blocco Firefox Suggest / telemetria Mozilla. |

### Regex Allow (`type = 2`)
| Regex | Motivo |
| :--- | :--- |
| `(\.\|^)online-metrix\.net$` | ThreatMetrix antifrode bancario e pagamenti (PagoPA/PayPal). |
| `(\.\|^)branch\.io$` | Branch deep-linking (PagoPA/PayPal). |
| `(\.\|^)apple\.com$` | Servizi Apple (compatibilità ecosistema iOS/macOS). |
| `(\.\|^)mzstatic\.com$` | CDN media/asset Apple (App Store/iTunes). |
| `(\.\|^)aaplimg\.com$` | CDN immagini/asset Apple. |

### Regex Deny (`type = 3`)
| Regex | Motivo |
| :--- | :--- |
| `(\.\|^)(netflix\|nflximg\|nflxext\|nflxvideo\|nflxso)\.(com\|net)$` | Blocco completo domini Netflix. |

---

## 3. Storico Interventi Principali

- **2026-11-30**: Pulizia `domainlist` (rimozione 10 regole ridondanti già coperte da regex), aggiunta commenti descrittivi su tutte le regole rimanenti ed esportazione CSV (`adlists.csv`, `domainlist.csv`).
- **2026-12-04**: Aggiunta eccezione `cdnb.mediasetinfinity.mediaset.it` per risolvere l'errore di riproduzione `PLAYBACK-AV--1000` sull'app Mediaset Infinity (iOS) causato dal blocco CNAME su `gnsnpaw.com`.
