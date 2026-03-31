#!/bin/bash
# Host firewall setup for WireGuard VPN server
# Run once on the host machine (not inside containers)
#
# Usage: sudo bash scripts/init-iptables.sh

set -e

echo "=== WireGuard VPN Host Firewall Setup ==="

# Default policies
ufw default deny incoming
ufw default allow outgoing

# SSH (management)
ufw allow 22/tcp comment 'SSH'

# WireGuard VPN (custom port)
ufw allow 29510/udp comment 'WireGuard VPN'

# NOTE: Web UI (51821) is NOT opened - use SSH tunnel:
#   ssh -L 51821:localhost:51821 user@server

echo ""
echo "Review the rules above, then enable:"
echo "  sudo ufw enable"
echo ""
echo "To access Web UI remotely:"
echo "  ssh -L 51821:localhost:51821 user@server"
echo "  Then open http://localhost:51821"
