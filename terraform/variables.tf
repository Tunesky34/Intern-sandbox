variable "team" {
  description = "Team name, e.g. lab-team-03. Every resource is named from this."
  type        = string
  validation {
    condition     = can(regex("^lab-team-[0-9]{2}$", var.team))
    error_message = "team must look like lab-team-03 (lab-team-01 .. lab-team-99)."
  }
}

variable "team_number" {
  description = "Numeric part of the team name (1-99). Drives the subnet 10.77.<n>.0/24."
  type        = number
  validation {
    condition     = var.team_number >= 1 && var.team_number <= 99
    error_message = "team_number must be 1..99."
  }
}

variable "libvirt_uri" {
  type    = string
  default = "qemu:///system"
}

variable "pool" {
  description = "libvirt storage pool for the team's volumes"
  type        = string
  default     = "default"
}

variable "base_image" {
  description = "Path (on the libvirt host) to an Ubuntu cloud image in qcow2 format"
  type        = string
}

variable "ssh_public_key_file" {
  description = "Public key installed for the VM user (used by Ansible)"
  type        = string
}

variable "vm_user" {
  type    = string
  default = "sandbox"
}

variable "vm_memory_mb" {
  type    = number
  default = 1024
}

variable "vm_vcpus" {
  type    = number
  default = 1
}

variable "vm_disk_gb" {
  type    = number
  default = 10
}
