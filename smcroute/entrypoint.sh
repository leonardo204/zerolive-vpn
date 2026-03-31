#!/bin/sh
set -e

echo "[smcroute] Waiting for wg0 interface..."
while ! ip link show wg0 >/dev/null 2>&1; do
    sleep 2
done
echo "[smcroute] wg0 interface detected"

# Enable multicast on WireGuard interface (disabled by default)
ip link set wg0 multicast on
echo "[smcroute] Multicast enabled on wg0"

# TTL adjustment for multicast packets crossing interfaces
iptables -t mangle -A PREROUTING -d 233.0.0.0/8 -p udp -j TTL --ttl-inc 1 2>/dev/null || true

echo "[smcroute] Starting smcrouted..."
exec smcrouted -n -l debug
