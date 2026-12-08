# ==============================================================================
# Unattended 100% Offline Kickstart Profile for Red Hat Enterprise Linux 9.6
# Source Media: rhel-9.6-x86_64-dvd.iso (12 GB Full DVD - BaseOS + AppStream)
# Mode: Air-gapped / Zero Network & Zero Workstation Callback (communicator="none")
# ==============================================================================

# Installation source: local full DVD ISO (zero Internet / zero RHSM)
cdrom
text
eula --agreed
skipx
firstboot --disable

# Localization
lang ${vm_guest_os_language}
keyboard --vckeymap=${vm_guest_os_keyboard} --xlayouts='${vm_guest_os_keyboard}'
timezone ${vm_guest_os_timezone} --utc

# Network profile (configured for cloned VMs without blocking offline install)
${network}

# Accounts and authentication
rootpw --lock
user --name=${ssh_username} --groups=wheel --iscrypted --password=${ssh_password_hash}

# Firewall, authselect and SELinux
firewall --enabled --ssh
authselect select sssd
selinux --${vm_selinux_mode}

# Storage and LVM layout
${storage}

# Core services enabled on first boot of cloned VMs
services --enabled=NetworkManager,sshd,vmtoolsd,chronyd%{ if vm_enable_cloudinit },cloud-init-local,cloud-init,cloud-config,cloud-final%{ endif }

# ==============================================================================
# Offline Package Selection (100% sourced from rhel-9.6-x86_64-dvd.iso)
# ==============================================================================
%packages --ignoremissing --excludedocs
@core
-iwl*firmware
sudo
open-vm-tools
perl
NetworkManager-initscripts-updown
chrony
ca-certificates
curl
bind-utils
iproute
net-tools
lsof
pciutils
tar
unzip
vim-minimal
rsyslog
audit
firewalld
python3
lvm2
xfsprogs
e2fsprogs
%{ if vm_enable_cloudinit ~}
cloud-init
cloud-utils-growpart
%{ endif ~}
%{ for pkg in additional_packages ~}
${pkg}
%{ endfor ~}
%end

# ==============================================================================
# Post-Installation Configuration, Hardening & Template Generalization
# Runs completely inside the installed RHEL 9.6 chroot (no SSH / no network)
# ==============================================================================
%post --log=/root/ks-post.log
set -euxo pipefail

# 1. Passwordless sudo for administrative template user
cat << 'EOF' > /etc/sudoers.d/${ssh_username}
${ssh_username} ALL=(ALL) NOPASSWD: ALL
EOF
chmod 0440 /etc/sudoers.d/${ssh_username}
sed -i 's/^.*requiretty/#Defaults requiretty/' /etc/sudoers 2>/dev/null || true

# 2. Optional SSH public key injection
if [ -n "${ssh_public_key}" ]; then
  install -d -m 0700 -o "${ssh_username}" -g "${ssh_username}" "/home/${ssh_username}/.ssh"
  printf '%s\n' '${ssh_public_key}' > "/home/${ssh_username}/.ssh/authorized_keys"
  chown "${ssh_username}:${ssh_username}" "/home/${ssh_username}/.ssh/authorized_keys"
  chmod 0600 "/home/${ssh_username}/.ssh/authorized_keys"
fi

# 3. SSH daemon baseline configuration
install -d -m 0755 /etc/ssh/sshd_config.d
cat << 'EOF' > /etc/ssh/sshd_config.d/99-template-baseline.conf
PermitRootLogin no
PubkeyAuthentication yes
PasswordAuthentication yes
EOF
chmod 0600 /etc/ssh/sshd_config.d/99-template-baseline.conf

# 4. VMware Tools & vSphere Guest OS Customization (GOSC) prerequisites
install -d -m 0755 /etc/vmware-tools
cat << 'EOF' > /etc/vmware-tools/tools.conf
[customization]
enable-custom-scripts = true

[guestinfo]
primary-nics = ens192,ens224,ens33,eth0
EOF
chmod 0644 /etc/vmware-tools/tools.conf

install -d -m 0755 /etc/sysconfig/network-scripts

# 5. Cloud-Init configuration for VMware vSphere (VMware GuestInfo & OVF datasources)
%{ if vm_enable_cloudinit ~}
if [ -d /etc/cloud ]; then
  if [ -f /etc/cloud/cloud.cfg ]; then
    sed -i 's/^ssh_pwauth:.*/ssh_pwauth: true/' /etc/cloud/cloud.cfg || true
    if grep -q '^disable_vmware_customization:' /etc/cloud/cloud.cfg; then
      sed -i 's/^disable_vmware_customization:.*/disable_vmware_customization: false/' /etc/cloud/cloud.cfg
    else
      echo 'disable_vmware_customization: false' >> /etc/cloud/cloud.cfg
    fi
  fi
  install -d -m 0755 /etc/cloud/cloud.cfg.d
  cat << 'EOF' > /etc/cloud/cloud.cfg.d/90-vmware-datasource.cfg
datasource_list: [ VMware, OVF, None ]
EOF
  chmod 0644 /etc/cloud/cloud.cfg.d/90-vmware-datasource.cfg
  cloud-init clean --logs --seed 2>/dev/null || true
fi
%{ endif ~}

# 6. Kernel network security baseline
cat << 'EOF' > /etc/sysctl.d/99-vm-baseline.conf
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.tcp_syncookies = 1
EOF
chmod 0644 /etc/sysctl.d/99-vm-baseline.conf

# 7. Enable core services
systemctl enable NetworkManager.service || true
systemctl enable sshd.service || true
systemctl enable vmtoolsd.service || true
systemctl enable chronyd.service || true
systemctl enable firewalld.service || true
systemctl enable auditd.service || true
systemctl enable rsyslog.service || true

# 8. Reset default hostname to localhost
echo "localhost.localdomain" > /etc/hostname

# 9. Template Generalization & Artifact Sanitization (adapted from packer-examples-for-vsphere)
# Clean Red Hat Subscription Manager artifacts
if command -v subscription-manager >/dev/null 2>&1; then
  subscription-manager clean 2>/dev/null || true
fi
rm -rf /var/log/rhsm /etc/pki/entitlement /etc/rhsm/facts 2>/dev/null || true

# Reset /etc/machine-id so every cloned VM generates a unique machine-id on first boot
truncate -s 0 /etc/machine-id
if [ -d /var/lib/dbus ]; then
  rm -f /var/lib/dbus/machine-id
  ln -sf /etc/machine-id /var/lib/dbus/machine-id
fi

# Remove SSH host keys (sshd-keygen regenerates unique keys per cloned VM)
rm -f /etc/ssh/ssh_host_*

# Remove udev persistent network bindings and strip MAC/UUID from NetworkManager profiles
rm -f /etc/udev/rules.d/70-persistent-net.rules /etc/udev/rules.d/80-net-setup-link.rules 2>/dev/null || true
if [ -d /etc/NetworkManager/system-connections ]; then
  for conn in /etc/NetworkManager/system-connections/*; do
    if [ -f "$conn" ]; then
      sed -i '/^uuid=/d;/^mac-address=/d;/^cloned-mac-address=/d' "$conn" 2>/dev/null || true
    fi
  done
fi

# Clean DNF caches, temporary files, logs, and installer kickstarts
dnf clean all 2>/dev/null || true
rm -rf /var/cache/dnf /var/cache/yum 2>/dev/null || true
rm -rf /tmp/* /var/tmp/* 2>/dev/null || true
find /var/log -type f -exec truncate -s 0 {} \; 2>/dev/null || true
rm -f /var/log/*.gz /var/log/*.[0-9] /var/log/*-[0-9]* 2>/dev/null || true
rm -f /root/anaconda-ks.cfg /root/original-ks.cfg /root/.bash_history 2>/dev/null || true
find /home -name ".bash_history" -delete 2>/dev/null || true

sync
%end

# ==============================================================================
# Clean self-poweroff (signals Packer communicator="none" to finalize template)
# ==============================================================================
poweroff --eject
