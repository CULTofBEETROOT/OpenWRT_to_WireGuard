#!/bin/sh
set -eu

# This is a household's wireguard VPN client on OPENwrt OS installed on eg. r6220 NETGEAR (or others) to a remote WireGuard server VPS (see. monVPNperso repository)
# you have to place your WireGuard client.conf file in a directory /root/scripts on the router (eg.r6220 NETGEAR)'s OPENwrt.
# If you want to know how to make these client.conf files, install a remote WireGuard VPS server, check : github CultOfBeetroot monVPNperso
# sh /root/scripts/router_turns_2_VPN_4_household.sh
# place your client.conf in /root/scripts/client.conf
# you have to place your WireGuard client.conf file in a directory /root/script on the router (eg.r6220 NETGEAR)'s OPENwrt.
# If you want to know how to make these client.conf files, install a remote WireGuard VPS server, check : github CultOfBeetroot monVPNperso
CONF="/root/scripts/client.conf"
WG_IF="wg0"
WG_PEER="wgpeer"
WG_ZONE="wg"
LAN_ZONE="lan"
WAN_ZONE="wan"

fail() { echo "ERROR: $*" >&2; exit 1; }

[ -r "$CONF" ] || fail "Cannot read $CONF. Save the WireGuard client file there first."
command -v uci >/dev/null 2>&1 || fail "uci is missing; this does not appear to be OpenWrt."

# Read a key from the standard WireGuard [Interface] or [Peer] file.
getval() {
    awk -v wanted="$1" -v section="$2" '
      /^\[Interface\][[:space:]]*$/ { current="Interface"; next }
      /^\[Peer\][[:space:]]*$/      { current="Peer"; next }
      /^[[:space:]]*[#;]/           { next }
      current == section {
        line=$0
        pos=index(line, "=")
        if (pos == 0) next
        key=substr(line, 1, pos-1)
        gsub(/[[:space:]]/, "", key)
        if (key == wanted) {
          value=substr(line, pos+1)
          sub(/^[[:space:]]*/, "", value)
          sub(/[[:space:]\r]*$/, "", value)
          print value
          exit
        }
      }' "$CONF"
}

PRIVKEY="$(getval PrivateKey Interface)"
ADDRESS="$(getval Address Interface)"
DNS="$(getval DNS Interface)"
PUBKEY="$(getval PublicKey Peer)"
ENDPOINT="$(getval Endpoint Peer)"
ALLOWED="$(getval AllowedIPs Peer)"
KEEPALIVE="$(getval PersistentKeepalive Peer)"
PSK="$(getval PresharedKey Peer)"

[ -n "$PRIVKEY" ] || fail "PrivateKey is missing from [Interface]."
[ -n "$ADDRESS" ] || fail "Address is missing from [Interface]."
[ -n "$PUBKEY" ] || fail "PublicKey is missing from [Peer]."
[ -n "$ENDPOINT" ] || fail "Endpoint is missing from [Peer]."

ALLOWED_CLEAN="$(printf '%s' "$ALLOWED" | tr -d '[:space:]')"
case ",$ALLOWED_CLEAN," in
  *,0.0.0.0/0,*) ;;
  *) fail "Peer AllowedIPs must include 0.0.0.0/0 for this IPv4 full-tunnel setup." ;;
esac

# Parse hostname-or-IPv4:port, or [IPv6]:port.
case "$ENDPOINT" in
  \[*\]:*)
    ENDPOINT_HOST="${ENDPOINT%%]*}"
    ENDPOINT_HOST="${ENDPOINT_HOST#\[}"
    ENDPOINT_PORT="${ENDPOINT##*:}"
    ;;
  *:*)
    ENDPOINT_HOST="${ENDPOINT%:*}"
    ENDPOINT_PORT="${ENDPOINT##*:}"
    ;;
  *)
    fail "Endpoint must include a port, such as vpn.example.net:51820."
    ;;
esac

case "$ENDPOINT_PORT" in
  ''|*[!0-9]*) fail "Endpoint port must be numeric." ;;
esac
[ "$ENDPOINT_PORT" -ge 1 ] && [ "$ENDPOINT_PORT" -le 65535 ] ||
  fail "Endpoint port must be between 1 and 65535."
[ -n "$ENDPOINT_HOST" ] || fail "Endpoint host is empty."

# Check the name option of actual firewall zone sections.
zone_exists() {
    for section in $(uci show firewall | sed -n 's/^firewall\.\([^=]*\)=zone$/\1/p'); do
        name="$(uci -q get "firewall.$section.name" 2>/dev/null || true)"
        [ "$name" = "$1" ] && return 0
    done
    return 1
}

zone_exists "$LAN_ZONE" || fail "Firewall zone '$LAN_ZONE' not found."
zone_exists "$WAN_ZONE" || fail "Firewall zone '$WAN_ZONE' not found."

echo "Installing WireGuard packages from the configured OpenWrt repositories..."
apk update
apk add wireguard-tools kmod-wireguard luci-proto-wireguard

# Configure WireGuard interface and peer.
uci -q delete "network.$WG_IF" || true
uci set "network.$WG_IF=interface"
uci set "network.$WG_IF.proto=wireguard"
uci set "network.$WG_IF.private_key=$PRIVKEY"

printf '%s' "$ADDRESS" | tr ',' '\n' |
while IFS= read -r addr; do
    addr="$(printf '%s' "$addr" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    [ -n "$addr" ] && uci add_list "network.$WG_IF.addresses=$addr"
done

uci -q delete "network.$WG_PEER" || true
uci set "network.$WG_PEER=wireguard_$WG_IF"
uci set "network.$WG_PEER.public_key=$PUBKEY"
uci set "network.$WG_PEER.endpoint_host=$ENDPOINT_HOST"
uci set "network.$WG_PEER.endpoint_port=$ENDPOINT_PORT"
uci set "network.$WG_PEER.route_allowed_ips=1"
uci add_list "network.$WG_PEER.allowed_ips=0.0.0.0/0"

if [ -n "$KEEPALIVE" ]; then
    uci set "network.$WG_PEER.persistent_keepalive=$KEEPALIVE"
fi
if [ -n "$PSK" ]; then
    uci set "network.$WG_PEER.preshared_key=$PSK"
fi

# Configure the VPN firewall zone and LAN-to-VPN forwarding.
uci -q delete "firewall.$WG_ZONE" || true
uci set "firewall.$WG_ZONE=zone"
uci set "firewall.$WG_ZONE.name=$WG_ZONE"
uci add_list "firewall.$WG_ZONE.network=$WG_IF"
uci set "firewall.$WG_ZONE.input=REJECT"
uci set "firewall.$WG_ZONE.output=ACCEPT"
uci set "firewall.$WG_ZONE.forward=REJECT"
uci set "firewall.$WG_ZONE.masq=1"
uci set "firewall.$WG_ZONE.mtu_fix=1"

uci -q delete firewall.lan_to_wg || true
uci set firewall.lan_to_wg=forwarding
uci set "firewall.lan_to_wg.src=$LAN_ZONE"
uci set "firewall.lan_to_wg.dest=$WG_ZONE"

# Remove LAN-to-WAN forwarding so LAN clients cannot fall back to the ISP.
for section in $(uci show firewall | sed -n 's/^firewall\.\([^=]*\)=forwarding$/\1/p'); do
    src="$(uci -q get "firewall.$section.src" 2>/dev/null || true)"
    dest="$(uci -q get "firewall.$section.dest" 2>/dev/null || true)"
    if [ "$src" = "$LAN_ZONE" ] && [ "$dest" = "$WAN_ZONE" ]; then
        uci -q delete "firewall.$section"
    fi
done

# Use the configured tunnel DNS as the router's upstream resolver.
if [ -n "$DNS" ]; then
    uci -q get 'dhcp.@dnsmasq[0]' >/dev/null 2>&1 ||
      fail "No dnsmasq section found in the DHCP configuration."

    uci -q delete 'dhcp.@dnsmasq[0].server' || true
    printf '%s' "$DNS" | tr ',' '\n' |
    while IFS= read -r server; do
        server="$(printf '%s' "$server" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
        [ -n "$server" ] && uci add_list "dhcp.@dnsmasq[0].server=$server"
    done
fi

uci commit network
uci commit firewall
uci commit dhcp

echo "Applying network and firewall configuration..."
echo "connection will soo interrupt or freeze... that's normal."
echo "If you want to can ssh-reconnect and type : "
echo "uci show network.wg0"
echo "uci show network.wgpeer"
echo "..to witness the wireguard client is on."
echo "Setup should show applied. Check the tunnel with: wg show"
echo "Confirm a recent handshake and test from a LAN device."
echo "This config routes IPv4 through WireGuard; it does not configure an IPv6 tunnel."

/etc/init.d/network restart
sleep 5
/etc/init.d/firewall restart
/etc/init.d/dnsmasq restart 2>/dev/null || true


