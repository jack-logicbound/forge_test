#!/bin/bash
# Forge recipe: baseline hardening for a Forge-managed app server. Runs as root via Forge.
# Pushed and run by `forge_sync.py apply` (stored in Forge as "baseline-hardening").
# Safe to re-run.
set -euo pipefail

# --- SSH: keys only. Root stays key-only (not "no"): Forge manages servers over root SSH.
cat > /etc/ssh/sshd_config.d/99-hardening.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
X11Forwarding no
EOF
systemctl reload ssh 2>/dev/null || systemctl reload sshd

# --- Automatic security updates
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y unattended-upgrades
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF

# --- cloudflared (Cloudflare Tunnel connector). The tunnel token is installed separately
#     by `forge_sync.py install-tunnel`, so it is never stored in this recipe.
mkdir -p --mode=0755 /usr/share/keyrings
curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" \
  > /etc/apt/sources.list.d/cloudflared.list
apt-get update -y
apt-get install -y cloudflared

# --- Clients for testing connectivity to the private DB droplet
apt-get install -y mysql-client redis-tools

echo "baseline-hardening applied on $(hostname) at $(date -u)"
