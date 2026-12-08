# ==============================================================================
# Input Variables Specification for Ubuntu 26.04 VMware Template Pipeline
# ==============================================================================

variable "vcenter_server" {
  type        = string
  description = "Fully qualified domain name or IP address of the vCenter Server instance."
}

variable "vcenter_user" {
  type        = string
  description = "Administrative username for vCenter authentication."
}

variable "vcenter_password" {
  type        = string
  description = "Password corresponding to the vCenter user account."
  sensitive   = true
}

variable "vcenter_insecure_connection" {
  type        = bool
  description = "Set to true to skip TLS certificate validation for vCenter."
  default     = true
}

variable "vcenter_datacenter" {
  type        = string
  description = "Target vSphere Datacenter object name."
}

variable "vcenter_cluster" {
  type        = string
  description = "Target vSphere Compute Cluster name hosting ESXi hypervisors."
}

variable "vcenter_host" {
  type        = string
  description = "Specific target ESXi host name within cluster."
  default     = ""
}

variable "vcenter_datastore" {
  type        = string
  description = "Target datastore name used for VM disk allocation."
}

variable "vcenter_network" {
  type        = string
  description = "Target virtual switch portgroup providing network connectivity."
}

variable "ip_wait_address" {
  type        = string
  description = "Optional CIDR IP address range filter for Packer SSH connection discovery (empty disables filter)."
  default     = ""
}

variable "vcenter_folder" {
  type        = string
  description = "Target virtual machine inventory folder for template organization."
  default     = ""
}

variable "vcenter_resource_pool" {
  type        = string
  description = "Target vSphere Resource Pool name within the cluster."
  default     = ""
}

variable "boot_order" {
  type        = string
  description = "Priority order of boot devices for the virtual machine."
  default     = "disk,cdrom"
}

variable "vm_cdrom_type" {
  type        = string
  description = "Virtual CD-ROM controller type ('ide' or 'sata')."
  default     = "sata"
}

variable "iso_paths" {
  type        = list(string)
  description = "List containing the datastore path to the Ubuntu 26.04 live server ISO image."
}

variable "vm_name" {
  type        = string
  description = "Name assigned to the virtual machine during build and converted template."
  default     = "tpl-ubuntu-2604-golden"
}

variable "vm_cpu_cores" {
  type        = number
  description = "Number of virtual CPU cores allocated per socket."
  default     = 2
}

variable "vm_cpu_sockets" {
  type        = number
  description = "Number of virtual CPU sockets allocated."
  default     = 1
}

variable "vm_mem_size" {
  type        = number
  description = "Size of system memory allocated to the virtual machine in megabytes."
  default     = 4096
}

variable "vm_disk_size" {
  type        = number
  description = "Size of primary OS virtual disk in megabytes (40960 MB = 40 GB)."
  default     = 40960
}

variable "vm_disk_thin" {
  type        = bool
  description = "Flag enabling thin disk provisioning format."
  default     = true
}

variable "ssh_username" {
  type        = string
  description = "Default administrative username created via cloud-init autoinstall."
  default     = "sysadmin"
}

variable "ssh_password" {
  type        = string
  description = "Password for the administrative user to establish SSH connectivity."
  sensitive   = true
}

variable "ssh_public_key" {
  type        = string
  description = "Optional SSH public key installed for the administrative user."
  sensitive   = true
  default     = ""
}

variable "ssh_timeout" {
  type        = string
  description = "Maximum duration Packer waits for SSH service availability before terminating."
  default     = "30m"
}

