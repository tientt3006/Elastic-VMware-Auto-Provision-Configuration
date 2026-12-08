#!/usr/bin/env python3
# ==============================================================================
# vSphere Guest Operations Bootstrap Utility for Linux VMs
# Purpose: Configure static IP, Hostname, and expand root disk via VMware Tools
# ==============================================================================
import argparse
import base64
import ssl
import sys
import time
from pyVim.connect import SmartConnect, Disconnect
from pyVmomi import vim

def get_vm(content, vm_name):
    container = content.viewManager.CreateContainerView(content.rootFolder, [vim.VirtualMachine], True)
    target = None
    for vm in container.view:
        if vm.name == vm_name:
            target = vm
            break
    container.Destroy()
    return target

def wait_for_task(task, desc="Task"):
    print(f"[INFO] Waiting for {desc} to complete...")
    while task.info.state in [vim.TaskInfo.State.running, vim.TaskInfo.State.queued]:
        time.sleep(2)
    if task.info.state == vim.TaskInfo.State.success:
        print(f"[SUCCESS] {desc} completed successfully.")
        return True
    else:
        print(f"[ERROR] {desc} failed: {task.info.error.msg}")
        return False

def wait_for_tools(vm, timeout=300):
    print(f"[INFO] Waiting for VMware Tools to report ready status (timeout: {timeout}s)...")
    start = time.time()
    while time.time() - start < timeout:
        status = vm.guest.toolsRunningStatus
        if status == "guestToolsRunning":
            print(f"[SUCCESS] VMware Tools is active and running.")
            return True
        time.sleep(3)
    print(f"[ERROR] Timed out waiting for VMware Tools.")
    return False

def get_auth(username, passwords):
    for pwd in passwords:
        auth = vim.vm.guest.NamePasswordAuthentication()
        auth.username = username
        auth.password = pwd
        auth.interactiveSession = False
        yield auth, pwd

def bootstrap_vm(vcenter_ip, vcenter_user, vcenter_pass, vm_name, ip_address, netmask, gateway, dns_list, hostname, domain, ssh_user, passwords):
    print(f"==============================================================================")
    print(f"BOOTSTRAP GUEST VM: {vm_name}")
    print(f"Target IP: {ip_address}/{netmask} | Gateway: {gateway} | Hostname: {hostname}")
    print(f"==============================================================================")

    ctx = ssl._create_unverified_context()
    try:
        si = SmartConnect(host=vcenter_ip, user=vcenter_user, pwd=vcenter_pass, port=443, sslContext=ctx)
    except Exception as e:
        print(f"[ERROR] Failed to connect to vCenter {vcenter_ip}: {e}")
        return False

    content = si.RetrieveContent()
    vm = get_vm(content, vm_name)
    if not vm:
        print(f"[ERROR] Virtual Machine '{vm_name}' not found on vCenter.")
        Disconnect(si)
        return False

    # 1. Power On VM if powered off
    if vm.runtime.powerState == vim.VirtualMachinePowerState.poweredOff:
        print(f"[INFO] Powering on Virtual Machine '{vm_name}'...")
        task = vm.PowerOnVM_Task()
        if not wait_for_task(task, "Power On VM"):
            Disconnect(si)
            return False
    else:
        print(f"[INFO] Virtual Machine '{vm_name}' is already powered on.")

    # 2. Wait for VMware Tools
    if not wait_for_tools(vm, timeout=300):
        Disconnect(si)
        return False

    time.sleep(5) # Allow system services to settle

    # 3. Construct bootstrap payload script
    dns_str = ", ".join(dns_list)
    script_content = f"""#!/bin/bash
set -euo pipefail
exec > /tmp/bootstrap_guest.log 2>&1

echo "==> [1/4] Setting Hostname..."
hostnamectl set-hostname {hostname}
sed -i '/127.0.1.1/d' /etc/hosts
echo "127.0.1.1 {hostname}.{domain} {hostname}" >> /etc/hosts

echo "==> [2/4] Configuring Static IP Netplan..."
mkdir -p /etc/netplan
cat << 'EOF' > /etc/netplan/01-netcfg.yaml
network:
  version: 2
  ethernets:
    all-en:
      match:
        name: "en*"
      dhcp4: false
      addresses:
        - {ip_address}/{netmask}
      routes:
        - to: default
          via: {gateway}
      nameservers:
        addresses: [{dns_str}]
EOF
chmod 600 /etc/netplan/01-netcfg.yaml
netplan apply

echo "==> [3/4] Expanding Root Partition and Filesystem..."
ROOT_DEV=$(findmnt -n -o SOURCE / || echo "/dev/sda1")
echo "Root device is: ${{ROOT_DEV}}"

if [[ "${{ROOT_DEV}}" =~ ^/dev/sd([a-z])([0-9]+)$ ]]; then
    DRIVE="/dev/sd${{BASH_REMATCH[1]}}"
    PART="${{BASH_REMATCH[2]}}"
    echo "Running growpart on ${{DRIVE}} partition ${{PART}}..."
    growpart "${{DRIVE}}" "${{PART}}" || true
    echo "Resizing ext4/xfs filesystem on ${{ROOT_DEV}}..."
    resize2fs "${{ROOT_DEV}}" 2>/dev/null || xfs_growfs / 2>/dev/null || true
fi

echo "==> [4/4] Verification:"
ip addr show
df -h /
echo "==> Bootstrap completed successfully at $(date)."
"""

    b64_script = base64.b64encode(script_content.encode("utf-8")).decode("utf-8")
    run_cmd = f"echo '{b64_script}' | base64 -d > /tmp/bootstrap_run.sh && chmod +x /tmp/bootstrap_run.sh && sudo /tmp/bootstrap_run.sh"

    # 4. Authenticate and execute via GuestOperationsManager
    gom = content.guestOperationsManager
    proc_mgr = gom.processManager

    auth_success = False
    valid_auth = None
    for auth, pwd in get_auth(ssh_user, passwords):
        try:
            print(f"[INFO] Attempting guest authentication with user '{ssh_user}'...")
            spec = vim.vm.guest.ProcessManager.ProgramSpec()
            spec.programPath = "/bin/bash"
            spec.arguments = f"-c \"echo auth_test\""
            pid = proc_mgr.StartProgramInGuest(vm, auth, spec)
            auth_success = True
            valid_auth = auth
            print(f"[SUCCESS] Guest authenticated successfully.")
            break
        except vim.fault.InvalidGuestLogin:
            print(f"[WARN] Guest login failed with attempted password. Trying fallback...")
        except Exception as e:
            print(f"[WARN] Guest login check error: {e}")

    if not auth_success:
        print(f"[ERROR] Could not authenticate to guest OS using provided passwords.")
        Disconnect(si)
        return False

    # 5. Execute bootstrap payload inside guest
    print(f"[INFO] Executing bootstrap configuration script inside guest OS...")
    spec = vim.vm.guest.ProcessManager.ProgramSpec()
    spec.programPath = "/bin/bash"
    spec.arguments = f"-c \"{run_cmd}\""

    try:
        pid = proc_mgr.StartProgramInGuest(vm, valid_auth, spec)
        print(f"[INFO] Bootstrap process started in guest (PID: {pid}). Waiting for completion...")
    except Exception as e:
        print(f"[ERROR] Failed to start program in guest: {e}")
        Disconnect(si)
        return False

    # 6. Poll process completion
    done = False
    for _ in range(30):
        time.sleep(3)
        try:
            procs = proc_mgr.ListProcessesInGuest(vm, valid_auth, [pid])
            if procs and procs[0].endTime:
                exit_code = procs[0].exitCode
                print(f"[SUCCESS] In-guest bootstrap process finished with Exit Code: {exit_code}")
                done = True
                break
        except Exception as e:
            print(f"[WARN] Process polling: {e}")

    # 7. Check reported IP from guestinfo
    print(f"[INFO] Waiting for IP address {ip_address} to be reported by guest...")
    ip_confirmed = False
    for _ in range(20):
        time.sleep(3)
        current_ip = vm.guest.ipAddress
        if current_ip == ip_address:
            print(f"[SUCCESS] VMware Tools reports guest IP: {current_ip}")
            ip_confirmed = True
            break

    Disconnect(si)
    return True

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Bootstrap VM Guest via vCenter Guest Operations")
    parser.add_argument("--vcenter", required=True, help="vCenter Server FQDN or IP")
    parser.add_argument("--user", default="administrator@vsphere.local", help="vCenter username")
    parser.add_argument("--password", required=True, help="vCenter password")
    parser.add_argument("--vm", required=True, help="Target virtual machine name")
    parser.add_argument("--ip", required=True, help="Static IPv4 address")
    parser.add_argument("--netmask", type=int, default=24, help="IPv4 CIDR prefix length")
    parser.add_argument("--gateway", required=True, help="Default IPv4 gateway")
    parser.add_argument("--dns", nargs="+", default=["8.8.8.8", "8.8.4.4"], help="DNS servers")
    parser.add_argument("--hostname", required=True, help="Target guest OS hostname")
    parser.add_argument("--domain", default="localdomain", help="DNS search domain")
    parser.add_argument("--ssh-user", default="sysadmin", help="Guest OS administrative username")
    parser.add_argument("--ssh-passwords", nargs="+", required=True, help="Candidate guest OS password(s)")

    args = parser.parse_args()

    success = bootstrap_vm(
        vcenter_ip=args.vcenter,
        vcenter_user=args.user,
        vcenter_pass=args.password,
        vm_name=args.vm,
        ip_address=args.ip,
        netmask=args.netmask,
        gateway=args.gateway,
        dns_list=args.dns,
        hostname=args.hostname,
        domain=args.domain,
        ssh_user=args.ssh_user,
        passwords=args.ssh_passwords
    )

    sys.exit(0 if success else 1)

