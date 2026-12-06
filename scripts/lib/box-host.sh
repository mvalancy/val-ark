#!/bin/bash
# Val Ark - the address other computers on the LAN should use to reach this box.
#
# Sourceable (no side effects): valark_box_host prints <label>.local while
# state/mdns.json says our name is announced, else the first private LAN IPv4, else
# localhost (valark_lan_ip: just the LAN IPv4). Same choice as server.js boxAddress(); same interface exclusions as
# lib/mdns.sh (SKIP_IFACE_RE) and server.js lanIp(): never a tunnel, VPN, container
# or bridge address. Needs STATE_DIR (for mdns.json); works without it.

valark_box_host() {
    local m="${STATE_DIR:-}/mdns.json" st label ip
    if [ -n "${STATE_DIR:-}" ] && [ -f "$m" ]; then
        st=$(sed -n 's/.*"state":"\([a-z]*\)".*/\1/p' "$m" | head -1)
        label=$(sed -n 's/.*"label":"\([A-Za-z0-9-]*\)".*/\1/p' "$m" | head -1)
        case "$st" in published|native) [ -n "$label" ] && { echo "${label}.local"; return; } ;; esac
    fi
    ip="$(valark_lan_ip)"
    echo "${ip:-localhost}"
}

# The box's private LAN IPv4, or nothing: the default route's source address (no packet
# is sent) when it leaves through a LAN interface, else the first private address on one.
valark_lan_ip() {
    local ip
    local skip='^(tailscale|ts|utun|wg|tun|zt|docker|br-|veth|virbr|lo)' priv='^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' dev line
    line=$(ip -4 route get 192.0.2.1 2>/dev/null | head -1)
    dev=$(printf '%s' "$line" | sed -n 's/.* dev \([^ ]*\).*/\1/p')
    ip=$(printf '%s' "$line" | sed -n 's/.* src \([0-9.]*\).*/\1/p')
    if [ -z "$ip" ] || [ -z "$dev" ] || printf '%s' "$dev" | grep -qE "$skip" || ! printf '%s' "$ip" | grep -qE "$priv"; then
        ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '{sub(/\/.*/, "", $4); sub(/@.*/, "", $2); print $2, $4}' \
            | while read -r dev a; do
                printf '%s' "$dev" | grep -qE "$skip" && continue
                printf '%s' "$a" | grep -qE "$priv" && { echo "$a"; break; }
              done)
    fi
    printf '%s\n' "$ip" | grep -E '^[0-9.]+$' || true
}
