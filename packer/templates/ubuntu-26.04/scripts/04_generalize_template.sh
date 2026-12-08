#!/bin/bash
set -euo pipefail

# ==============================================================================
# Script: 04_generalize_template.sh
# Purpose: Deep OS sanitization, machine-id reset, and cloud-init preparation
#          Ensures template is fully generalized for Terraform automation.
# ==============================================================================

echo "==> Preparing cloud-init for VMware vSphere customization..."

# Configure Cloud-Init datasources to support VMware guestinfo metadata & userdata
mkdir -p /etc/cloud/cloud.cfg.d

cat << 'EOF' > /etc/cloud/cloud.cfg.d/99-vmware-datasources.cfg
datasource_list: [ VMware, NoCloud, None ]
datasource:
  VMware:
    allow_raw_data: true
EOF

rm -f /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg

# Clean cloud-init artifacts
cloud-init clean --logs --seed

echo "==> Configuring SSH host key regeneration on first boot..."
rm -f /etc/ssh/ssh_host_*

cat << 'EOF' > /etc/systemd/system/regenerate-ssh-host-keys.service
[Unit]
Description=Regenerate SSH host keys on first boot
Before=ssh.service
ConditionFileNotEmpty=!/etc/ssh/ssh_host_rsa_key

[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl enable regenerate-ssh-host-keys.service

echo "==> Truncating machine-id to ensure unique DHCP lease allocation..."
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id

echo "==> Sanitizing temporary files, package caches and logs..."
apt-get clean -y
apt-get autoremove -y
rm -rf /var/lib/apt/lists/*

find /var/log -type f -exec truncate -s 0 {} +

rm -rf /var/lib/dhcp/* /var/lib/dhcpcd/* /var/lib/NetworkManager/*
rm -f /etc/netplan/*.yaml /etc/netplan/*.yml
rm -rf /tmp/* /var/tmp/*

truncate -s 0 ~/.bash_history /root/.bash_history || true
history -c || true

echo "==> Golden template generalization complete for Ubuntu 26.04."

