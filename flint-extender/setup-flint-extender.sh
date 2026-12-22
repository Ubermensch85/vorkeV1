#!/bin/sh
# ==============================================================================
# GL.iNet Flint (GL-AX1800, 1st Gen) — Seamless 5 GHz Wireless Extender Tuning
# Target LAN: TP-Link EX820v (192.168.0.1, Ch 48, 80 MHz) + Vorke Pi-hole (192.168.0.8)
# ==============================================================================
# PREREQUISITE:
#   1. Factory reset the Flint (GL-AX1800).
#   2. Connect to its GUI (192.168.8.1) -> Network -> Network Mode -> Extender.
#   3. Join the TP-Link EX820v 5 GHz SSID (Channel 48) with its Wi-Fi password.
#   4. Once joined, copy & run this script via SSH on the Flint:
#        scp setup-flint-extender.sh root@<FLINT_IP>:/tmp/
#        ssh root@<FLINT_IP> "sh /tmp/setup-flint-extender.sh"
# ==============================================================================

set -eu

FLINT_STATIC_IP="192.168.0.12"
GATEWAY_IP="192.168.0.1"
PIHOLE_DNS="192.168.0.8"
TX_POWER_5G="21" # dBm (~125 mW): balanced cell size & strong 5 GHz backhaul (<23 dBm EU limit)

echo ">>> [1/5] Checking current GL.iNet wireless interfaces..."
# Detect the 5 GHz radio device (usually wifi0 on GL-AX1800 QSDK / radio0 on mainline OpenWrt)
RADIO_5G=""
RADIO_2G=""
for dev in $(uci show wireless | awk -F'[.=]' '/=wifi-device$/ {print $2}'); do
    band=$(uci -q get "wireless.${dev}.band" || true)
    hwmode=$(uci -q get "wireless.${dev}.hwmode" || true)
    channel=$(uci -q get "wireless.${dev}.channel" || true)
    if [ "$band" = "5g" ] || echo "$hwmode" | grep -q "a" || [ "${channel:-0}" -ge 36 ] 2>/dev/null; then
        RADIO_5G="$dev"
    else
        RADIO_2G="$dev"
    fi
done

if [ -z "$RADIO_5G" ]; then
    echo "ERROR: Could not detect 5 GHz radio device. Check 'uci show wireless'."
    exit 1
fi
echo "    Detected 5 GHz radio: $RADIO_5G | 2.4 GHz radio: ${RADIO_2G:-none}"

# Detect active STA (uplink to TP-Link EX820v) to mirror exact SSID & encryption/key
STA_IFACE=""
for iface in $(uci show wireless | awk -F'[.=]' '/=wifi-iface$/ {print $2}'); do
    mode=$(uci -q get "wireless.${iface}.mode" || true)
    if [ "$mode" = "sta" ]; then
        STA_IFACE="$iface"
        break
    fi
done

if [ -z "$STA_IFACE" ]; then
    echo "ERROR: No 'sta' wireless uplink found! Please configure Extender Mode in GL.iNet GUI first."
    exit 1
fi

MAIN_SSID=$(uci -q get "wireless.${STA_IFACE}.ssid")
MAIN_KEY=$(uci -q get "wireless.${STA_IFACE}.key")
echo "    Uplink STA found: $STA_IFACE (SSID: $MAIN_SSID)"

echo ">>> [2/5] Disabling 2.4 GHz radio & Guest Wi-Fi (5 GHz-only architecture)..."
if [ -n "$RADIO_2G" ]; then
    uci set "wireless.${RADIO_2G}.disabled=1"
    uci set "wireless.${RADIO_2G}.country=IT"
fi
for iface in $(uci show wireless | awk -F'[.=]' '/=wifi-iface$/ {print $2}'); do
    dev=$(uci -q get "wireless.${iface}.device" || true)
    if [ "$dev" = "$RADIO_2G" ] || echo "$iface" | grep -qi "guest"; then
        uci set "wireless.${iface}.disabled=1"
    fi
done

echo ">>> [3/5] Tuning 5 GHz radio & AP for Mesh-like roaming (Channel 48, 80MHz, TWT OFF, 802.11k/v)..."
uci set "wireless.${RADIO_5G}.disabled=0"
uci set "wireless.${RADIO_5G}.country=IT"
uci set "wireless.${RADIO_5G}.channel=48"
uci set "wireless.${RADIO_5G}.htmode=HE80"
uci set "wireless.${RADIO_5G}.txpower=${TX_POWER_5G}"
uci set "wireless.${RADIO_5G}.he_bss_color=16"
# Disable TWT to eliminate Apple FaceTime/VoIP micro-sleep jitter
uci set "wireless.${RADIO_5G}.he_twt_required=0"
uci set "wireless.${STA_IFACE}.encryption=psk2+ccmp"

# Configure 5 GHz AP interface to match TP-Link EX820v seamlessly
for iface in $(uci show wireless | awk -F'[.=]' '/=wifi-iface$/ {print $2}'); do
    dev=$(uci -q get "wireless.${iface}.device" || true)
    mode=$(uci -q get "wireless.${iface}.mode" || true)
    if [ "$dev" = "$RADIO_5G" ] && [ "$mode" = "ap" ] && ! echo "$iface" | grep -qi "guest"; then
        echo "    Configuring 5 GHz AP interface: $iface"
        uci set "wireless.${iface}.disabled=0"
        uci set "wireless.${iface}.ssid=${MAIN_SSID}"
        uci set "wireless.${iface}.encryption=psk2+ccmp"
        uci set "wireless.${iface}.key=${MAIN_KEY}"
        # Seamless roaming assistance (802.11k RRM + 802.11v BSS Transition)
        # Note: 802.11r is intentionally OFF for clean interoperability with TP-Link EX820v
        uci set "wireless.${iface}.ieee80211k=1"
        uci set "wireless.${iface}.bss_transition=1"
        uci set "wireless.${iface}.ieee80211r=0"
        uci set "wireless.${iface}.wmm=1"
        uci set "wireless.${iface}.wds=0"
        uci set "wireless.${iface}.disassoc_low_ack=1"
    fi
done

echo ">>> [4/5] Configuring Static Management IP (${FLINT_STATIC_IP}) & Pi-hole DNS (${PIHOLE_DNS})..."
# Ensure DHCP server is completely disabled (TP-Link EX820v is the sole DHCP server)
uci set dhcp.lan.ignore='1'
uci set dhcp.lan.dhcpv6='disabled'
uci set dhcp.lan.ra='disabled'

# Set Flint management DNS to Pi-hole and static IP if relay bridge is active
uci set "network.lan.gateway=${GATEWAY_IP}"
uci -q del network.lan.dns || true
uci add_list "network.lan.dns=${PIHOLE_DNS}"
if uci -q get network.wwan >/dev/null 2>&1; then
    uci set network.wwan.proto='static'
    uci set "network.wwan.ipaddr=${FLINT_STATIC_IP}"
    uci set network.wwan.netmask='255.255.255.0'
    uci set "network.wwan.gateway=${GATEWAY_IP}"
    uci -q del network.wwan.dns || true
    uci add_list "network.wwan.dns=${PIHOLE_DNS}"
fi

echo ">>> [5/5] Enabling Packet Steering, tuning kmwan & disabling unneeded services..."
uci set network.globals.packet_steering='1'
# Keep kmwan enabled (required by gl_led for solid online LED), replace Google/OpenDNS pings with Quad9 + Cloudflare Security
uci set kmwan.global.enable='1' 2>/dev/null || true
uci -q delete kmwan.wwan.tracks || true
uci add_list kmwan.wwan.tracks='ping,9.9.9.9'
uci add_list kmwan.wwan.tracks='ping,1.1.1.2'
uci commit kmwan 2>/dev/null || true

for svc in adguardhome gl_ddns gl_tertf tailscale avahi-daemon; do
    if [ -x "/etc/init.d/${svc}" ]; then
        "/etc/init.d/${svc}" stop 2>/dev/null || true
        "/etc/init.d/${svc}" disable 2>/dev/null || true
    fi
done

uci commit wireless
uci commit dhcp
uci commit network

echo ">>> Reloading network and wireless..."
/etc/init.d/dnsmasq restart 2>/dev/null || true
wifi reload
/etc/init.d/network reload
/etc/init.d/packet_steering reload 2>/dev/null || true

echo ""
echo "=================================================================="
echo " DONE! GL.iNet Flint (GL-AX1800) configured as 5 GHz Extender."
echo " - Management IP : http://${FLINT_STATIC_IP}"
echo " - Uplink & AP   : 5 GHz Channel 48 (80 MHz), SSID: ${MAIN_SSID}"
echo " - 2.4 GHz Radio : DISABLED"
echo " - Roaming Tuning: 802.11k + 802.11v ON, TWT OFF, TX=${TX_POWER_5G} dBm"
echo " - DHCP / DNS    : DHCP OFF -> TP-Link (192.168.0.1) + Pi-hole (${PIHOLE_DNS})"
echo "=================================================================="
