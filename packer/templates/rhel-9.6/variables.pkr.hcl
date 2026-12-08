# ==============================================================================
# Packer Variables Specification - Red Hat Enterprise Linux 9.6 Golden Template
# Fully Offline / Air-Gapped Build Pipeline (CD-ROM OEMDRV + communicator="none")
# ==============================================================================

# --- vCenter Server Credentials ---
variable "vcenter_server" {
  type        = string
  description = "Fully qualified domain name or IP address of the vCenter Server."
}

variable "vcenter_user" {
  type        = string
  description = "Administrative username for vCenter API operations."
}

variable "vcenter_password" {
  type        = string
  description = "Password for vCenter administrative user (injected via PKR_VAR_vcenter_password)."
  sensitive   = true
}

variable "vcenter_insecure_connection" {
  type        = bool
  description = "Skip TLS certificate verification for vCenter Server."
  default     = true
}

# --- vSphere Infrastructure Placement ---
variable "vcenter_datacenter" {
  type        = string
  description = "Target vSphere Datacenter name."
}

variable "vcenter_cluster" {
  type        = string
  description = "Target vSphere Compute Cluster name."
  default     = ""
}

variable "vcenter_host" {
  type        = string
  description = "Optional target ESXi host name inside the cluster."
  default     = ""
}

variable "vcenter_resource_pool" {
  type        = string
  description = "Target Resource Pool name (empty uses cluster root resource pool)."
  default     = ""
}

variable "vcenter_datastore" {
  type        = string
  description = "Target shared VMFS datastore for the VM template."
}

variable "vcenter_folder" {
  type        = string
  description = "Target vCenter VM and Template inventory folder."
  default     = "vm-templates"
}

variable "vcenter_network" {
  type        = string
  description = "Target virtual portgroup attached to the template vmxnet3 NIC (no DHCP or routing required during offline build)."
}

variable "set_host_for_datastore_uploads" {
  type        = bool
  description = "Upload temporary virtual CD-ROM media directly through the target ESXi host."
  default     = true
}

# --- Virtual Machine Identity & Hardware ---
variable "vm_name" {
  type        = string
  description = "Name assigned to the RHEL 9.6 golden template in vCenter."
  default     = "tpl-rhel-9.6-golden"
}

variable "vm_guest_os_type" {
  type        = string
  description = "vSphere Guest OS identifier for Red Hat Enterprise Linux 9 (64-bit)."
  default     = "rhel9_64Guest"
}

variable "vm_firmware" {
  type        = string
  description = "Virtual machine boot firmware (efi, efi-secure, or bios)."
  default     = "efi"
  validation {
    condition     = contains(["bios", "efi", "efi-secure"], var.vm_firmware)
    error_message = "The vm_firmware value must be one of: bios, efi, or efi-secure."
  }
}

variable "vm_version" {
  type        = number
  description = "vSphere virtual machine hardware compatibility version."
  default     = 19
}

variable "vm_cpu_cores" {
  type        = number
  description = "Total vCPU count allocated during build."
  default     = 2
}

variable "vm_cpu_sockets" {
  type        = number
  description = "Cores per socket during build."
  default     = 1
}

variable "vm_cpu_hot_add" {
  type        = bool
  description = "Enable CPU hot-add on the template."
  default     = false
}

variable "vm_mem_size" {
  type        = number
  description = "Memory size in MB during build (recommended >= 4096 MB for RHEL 9.6 DVD Anaconda)."
  default     = 4096
}

variable "vm_mem_hot_add" {
  type        = bool
  description = "Enable memory hot-add on the template."
  default     = false
}

variable "vm_disk_size" {
  type        = number
  description = "Primary disk capacity in MB (default 40960 = 40 GB)."
  default     = 40960
}

variable "vm_disk_thin" {
  type        = bool
  description = "Enable thin provisioning for the primary disk."
  default     = true
}

variable "vm_disk_controller_type" {
  type        = list(string)
  description = "Virtual SCSI controller type."
  default     = ["pvscsi"]
}

variable "vm_network_card" {
  type        = string
  description = "Virtual network adapter type."
  default     = "vmxnet3"
}

variable "vm_cdrom_type" {
  type        = string
  description = "Virtual CD-ROM controller type (sata or ide)."
  default     = "sata"
  validation {
    condition     = contains(["ide", "sata"], var.vm_cdrom_type)
    error_message = "The vm_cdrom_type value must be either sata or ide."
  }
}

variable "boot_order" {
  type        = string
  description = "Virtual machine boot device order."
  default     = "disk,cdrom"
}

variable "boot_wait" {
  type        = string
  description = "Wait duration before sending GRUB boot keystrokes."
  default     = "8s"
}

# --- Installation Media (12 GB rhel-9.6-x86_64-dvd.iso) ---
variable "iso_paths" {
  type        = list(string)
  description = "Datastore or Content Library path to rhel-9.6-x86_64-dvd.iso."
}

# --- Guest OS Localization, Security & Packages ---
variable "vm_guest_os_language" {
  type        = string
  description = "Guest OS locale."
  default     = "en_US.UTF-8"
}

variable "vm_guest_os_keyboard" {
  type        = string
  description = "Guest OS keyboard layout."
  default     = "us"
}

variable "vm_guest_os_timezone" {
  type        = string
  description = "Guest OS timezone."
  default     = "Asia/Ho_Chi_Minh"
}

variable "vm_selinux_mode" {
  type        = string
  description = "SELinux mode configured in template (enforcing, permissive, or disabled)."
  default     = "enforcing"
  validation {
    condition     = contains(["enforcing", "permissive", "disabled"], var.vm_selinux_mode)
    error_message = "The vm_selinux_mode value must be enforcing, permissive, or disabled."
  }
}

variable "vm_enable_cloudinit" {
  type        = bool
  description = "Install and configure cloud-init with VMware/OVF datasource support from the offline DVD."
  default     = true
}

variable "additional_packages" {
  type        = list(string)
  description = "Optional extra RPM packages available on the RHEL 9.6 DVD BaseOS/AppStream repos."
  default     = []
}

# --- Modular Partitioning & LVM Layout (adapted from packer-examples-for-vsphere) ---
variable "vm_disk_device" {
  type        = string
  description = "Target primary block device name inside guest OS."
  default     = "sda"
}

variable "vm_disk_use_swap" {
  type        = bool
  description = "Create a swap logical volume in LVM."
  default     = true
}

variable "vm_disk_swap_size_mb" {
  type        = number
  description = "Swap logical volume size in MB when vm_disk_use_swap is true."
  default     = 2048
}

# --- Optional Static Build Network (Not required when offline; kept for flexibility) ---
variable "vm_network_device" {
  type        = string
  description = "Optional NIC device name for Kickstart network directive (default: link)."
  default     = "link"
}

variable "vm_ip_address" {
  type        = string
  description = "Optional static IPv4 address for template default profile (null = DHCP, no build-time activation)."
  default     = null
}

variable "vm_ip_netmask" {
  type        = number
  description = "Optional CIDR prefix length if vm_ip_address is specified (e.g., 24)."
  default     = 24
}

variable "vm_ip_gateway" {
  type        = string
  description = "Optional default gateway if vm_ip_address is specified."
  default     = null
}

variable "vm_dns_list" {
  type        = list(string)
  description = "Optional DNS servers if vm_ip_address is specified."
  default     = []
}

# --- Template User Credentials ---
variable "ssh_username" {
  type        = string
  description = "Administrative sudo user created inside the RHEL 9.6 template."
  default     = "sysadmin"
}

variable "ssh_password" {
  type        = string
  description = "Optional plaintext password (compatibility with packer/build.sh; unused when communicator='none')."
  sensitive   = true
  default     = ""
}

variable "ssh_password_hash" {
  type        = string
  description = "SHA-512 crypt password hash ($6$...) injected into Kickstart user directive."
  sensitive   = true
}

variable "ssh_public_key" {
  type        = string
  description = "Optional SSH public key injected into ~/.ssh/authorized_keys."
  default     = ""
}

# --- Lifecycle, Shutdown & Output Options ---
variable "shutdown_timeout" {
  type        = string
  description = "Maximum wait duration for unattended offline Kickstart install and self-poweroff (default: 60m)."
  default     = "60m"
}

variable "convert_to_template" {
  type        = bool
  description = "Convert built VM into a vSphere Template (must be false if exporting to Content Library with destroy=true)."
  default     = true
}

variable "content_library_enabled" {
  type        = bool
  description = "Optional: export finalized VM to a vSphere Content Library."
  default     = false
}

variable "content_library_name" {
  type        = string
  description = "Target vSphere Content Library name when content_library_enabled is true."
  default     = ""
}

variable "content_library_ovf" {
  type        = bool
  description = "Export as OVF template into Content Library."
  default     = true
}

variable "content_library_destroy" {
  type        = bool
  description = "Delete source VM after Content Library export."
  default     = true
}
