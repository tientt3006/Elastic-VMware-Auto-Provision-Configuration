# ==============================================================================
# Automated Red Hat Enterprise Linux 9.6 Golden Template Pipeline for vSphere
# Architecture:
#   - Reference: Broadcom/VMware packer-examples-for-vsphere (RHEL 9)
#   - 100% Offline DVD Install: rhel-9.6-x86_64-dvd.iso (12 GB BaseOS+AppStream)
#   - Zero Workstation Callback: Kickstart delivered via virtual CD-ROM (OEMDRV)
#   - Zero Network / Zero DHCP / Zero SSH Dependency: communicator = "none"
#     (All hardening, open-vm-tools, cloud-init, and sanitization run in %post,
#      ending with `poweroff --eject`; Packer waits for shutdown, strips all
#      CD-ROMs via remove_cdrom = true, and converts directly to a vSphere Template)
# ==============================================================================

packer {
  required_version = ">= 1.9.0"
  required_plugins {
    vsphere = {
      version = ">= 1.2.0"
      source  = "github.com/hashicorp/vsphere"
    }
  }
}

locals {
  build_date        = formatdate("YYYY-MM-DD hh:mm ZZZ", timestamp())
  build_description = "RHEL 9.6 Golden Template (Offline DVD / Zero-Network Build)\nBuilt on: ${local.build_date}\nBuilt by: HashiCorp Packer ${packer.version}"

  network_content = templatefile("${path.root}/data/network.pkrtpl.hcl", {
    device  = var.vm_network_device
    ip      = var.vm_ip_address
    netmask = var.vm_ip_netmask
    gateway = var.vm_ip_gateway
    dns     = var.vm_dns_list
  })

  storage_content = templatefile("${path.root}/data/storage.pkrtpl.hcl", {
    device       = var.vm_disk_device
    firmware     = var.vm_firmware
    use_swap     = var.vm_disk_use_swap
    swap_size_mb = var.vm_disk_swap_size_mb
  })

  kickstart_content = templatefile("${path.root}/data/ks.pkrtpl.hcl", {
    vm_guest_os_language = var.vm_guest_os_language
    vm_guest_os_keyboard = var.vm_guest_os_keyboard
    vm_guest_os_timezone = var.vm_guest_os_timezone
    vm_selinux_mode      = var.vm_selinux_mode
    vm_enable_cloudinit  = var.vm_enable_cloudinit
    additional_packages  = var.additional_packages
    ssh_username         = var.ssh_username
    ssh_password_hash    = var.ssh_password_hash
    ssh_public_key       = var.ssh_public_key
    network              = local.network_content
    storage              = local.storage_content
  })

  # Boot sequence adapted for both EFI (efi / efi-secure) and legacy BIOS
  boot_command_efi = [
    "<up><wait>",
    "e<wait>",
    "<down><down><end><wait>",
    " inst.text inst.ks=hd:LABEL=OEMDRV:/ks.cfg",
    "<enter><wait>",
    "<leftCtrlOn>x<leftCtrlOff>"
  ]

  boot_command_bios = [
    "<up><wait>",
    "<tab><wait>",
    " inst.text inst.ks=hd:LABEL=OEMDRV:/ks.cfg",
    "<enter>"
  ]
}

source "vsphere-iso" "rhel9" {
  # vCenter Server connection
  vcenter_server      = var.vcenter_server
  username            = var.vcenter_user
  password            = var.vcenter_password
  insecure_connection = var.vcenter_insecure_connection

  # Infrastructure placement
  datacenter                     = var.vcenter_datacenter
  cluster                        = var.vcenter_cluster != "" ? var.vcenter_cluster : null
  host                           = var.vcenter_host != "" ? var.vcenter_host : null
  resource_pool                  = var.vcenter_resource_pool != "" ? var.vcenter_resource_pool : null
  datastore                      = var.vcenter_datastore
  folder                         = var.vcenter_folder != "" ? var.vcenter_folder : null
  set_host_for_datastore_uploads = var.set_host_for_datastore_uploads

  # Virtual machine metadata & lifecycle
  vm_name              = var.vm_name
  guest_os_type        = var.vm_guest_os_type
  firmware             = var.vm_firmware
  vm_version           = var.vm_version
  notes                = local.build_description
  tools_upgrade_policy = true

  # Compute & storage hardware
  CPUs                 = var.vm_cpu_cores
  cpu_cores            = var.vm_cpu_sockets
  CPU_hot_plug         = var.vm_cpu_hot_add
  RAM                  = var.vm_mem_size
  RAM_hot_plug         = var.vm_mem_hot_add
  RAM_reserve_all      = false
  disk_controller_type = var.vm_disk_controller_type

  storage {
    disk_size             = var.vm_disk_size
    disk_thin_provisioned = var.vm_disk_thin
  }

  # Network adapter present for cloned VMs (not used for build-time connectivity)
  network_adapters {
    network      = var.vcenter_network
    network_card = var.vm_network_card
  }

  # Installation media (12 GB RHEL 9.6 DVD + virtual OEMDRV Kickstart CD-ROM)
  cdrom_type = var.vm_cdrom_type
  iso_paths  = var.iso_paths
  cd_content = {
    "/ks.cfg" = local.kickstart_content
  }
  cd_label = "OEMDRV"

  # Remove ALL CD-ROM drives upon completion to prevent clone 94% metadata hangs
  remove_cdrom = true

  # Unattended boot sequence
  boot_order   = var.boot_order
  boot_wait    = var.boot_wait
  boot_command = var.vm_firmware == "bios" ? local.boot_command_bios : local.boot_command_efi

  # Zero-Network / Zero-Callback Mode:
  # - Skips StepWaitForIp (no DHCP required)
  # - Skips StepConnect (no SSH/network route from workstation to VM required)
  # - StepShutdown waits up to shutdown_timeout for Kickstart `poweroff --eject`
  communicator     = "none"
  shutdown_timeout = var.shutdown_timeout

  # Template conversion & optional Content Library export
  convert_to_template = var.content_library_enabled ? false : var.convert_to_template

  dynamic "content_library_destination" {
    for_each = var.content_library_enabled && var.content_library_name != "" ? [1] : []
    content {
      library     = var.content_library_name
      description = local.build_description
      ovf         = var.content_library_ovf
      destroy     = var.content_library_destroy
    }
  }
}

build {
  name    = "rhel-9.6-offline"
  sources = ["source.vsphere-iso.rhel9"]

  post-processor "manifest" {
    output     = "${path.root}/manifests/rhel-9.6-manifest.json"
    strip_path = true
    custom_data = {
      vm_name             = var.vm_name
      guest_os_type       = var.vm_guest_os_type
      firmware            = var.vm_firmware
      vcenter_server      = var.vcenter_server
      vcenter_datacenter  = var.vcenter_datacenter
      vcenter_cluster     = var.vcenter_cluster
      vcenter_datastore   = var.vcenter_datastore
      vcenter_folder      = var.vcenter_folder
      build_mode          = "offline-zero-network-cdrom"
      vm_enable_cloudinit = "${var.vm_enable_cloudinit}"
    }
  }
}
