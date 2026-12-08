# ==============================================================================
# Automated Ubuntu 26.04 LTS Golden Image Template Pipeline for VMware vSphere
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

source "vsphere-iso" "ubuntu" {
  # vCenter connection configuration
  vcenter_server      = var.vcenter_server
  username            = var.vcenter_user
  password            = var.vcenter_password
  insecure_connection = var.vcenter_insecure_connection

  # Infrastructure placement
  datacenter                     = var.vcenter_datacenter
  cluster                        = var.vcenter_cluster
  host                           = var.vcenter_host != "" ? var.vcenter_host : null
  resource_pool                  = var.vcenter_resource_pool != "" ? var.vcenter_resource_pool : null
  datastore                      = var.vcenter_datastore
  folder                         = var.vcenter_folder != "" ? var.vcenter_folder : null
  set_host_for_datastore_uploads = true

  # Virtual machine identity and lifecycle
  vm_name             = var.vm_name
  convert_to_template = true
  remove_cdrom        = true

  # Hardware specifications
  guest_os_type   = "ubuntu64Guest"
  firmware        = "efi"
  cdrom_type      = var.vm_cdrom_type
  CPUs            = var.vm_cpu_cores
  cpu_cores       = var.vm_cpu_sockets
  RAM             = var.vm_mem_size
  RAM_reserve_all = false

  # Storage configuration
  disk_controller_type = ["pvscsi"]
  storage {
    disk_size             = var.vm_disk_size
    disk_thin_provisioned = var.vm_disk_thin
  }

  # Virtual networking
  network_adapters {
    network      = var.vcenter_network
    network_card = "vmxnet3"
  }

  # Installation media source
  iso_paths = var.iso_paths

  # Autoinstall configuration delivery via virtual CD-ROM (cidata)
  cd_files = ["${path.root}/http/user-data", "${path.root}/http/meta-data"]
  cd_label = "cidata"

  # Boot command for Ubuntu 26.04 Subiquity autoinstall
  boot_order = var.boot_order
  boot_wait  = "6s"
  boot_command = [
    "c<wait>",
    "search --set=root --file /casper/vmlinuz<enter><wait>",
    "linux /casper/vmlinuz --- autoinstall ds=nocloud<enter><wait5s>",
    "initrd /casper/initrd<enter><wait5s>",
    "boot<enter>"
  ]

  # SSH communicator setup
  communicator      = "ssh"
  ssh_username      = var.ssh_username
  ssh_password      = var.ssh_password
  ssh_timeout       = var.ssh_timeout
  ip_wait_address   = var.ip_wait_address
  ip_settle_timeout = "5s"

  # Graceful guest shutdown
  shutdown_command = "echo '${var.ssh_password}' | sudo -S poweroff"
  shutdown_timeout = "10m"
}

build {
  sources = ["source.vsphere-iso.ubuntu"]

  # Automated baseline hardening and OS generalization
  provisioner "shell" {
    environment_vars = [
      "DEBIAN_FRONTEND=noninteractive"
    ]
    execute_command = "echo '${var.ssh_password}' | sudo -S -E sh -c '{{ .Vars }} {{ .Path }}'"
    scripts = [
      "${path.root}/scripts/01_install_open_vm_tools.sh",
      "${path.root}/scripts/02_harden_ssh.sh",
      "${path.root}/scripts/03_configure_ufw.sh",
      "${path.root}/scripts/04_generalize_template.sh"
    ]
  }
}

