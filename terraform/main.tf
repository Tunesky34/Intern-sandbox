# Per-team network + VM on libvirt. All names start with var.team so the leftover check can find them.

locals {
  subnet  = "10.77.${var.team_number}.0/24"
  gateway = cidrhost(local.subnet, 1)
  vm_ip   = cidrhost(local.subnet, 10)

  user_data = "#cloud-config\n${yamlencode({
    hostname         = "${var.team}-vm"
    manage_etc_hosts = true
    users = [{
      name                = var.vm_user
      groups              = ["sudo"]
      shell               = "/bin/bash"
      sudo                = "ALL=(ALL) NOPASSWD:ALL"
      lock_passwd         = true
      ssh_authorized_keys = [trimspace(file(var.ssh_public_key_file))]
    }]
  })}"

  network_config = yamlencode({
    version = 2
    ethernets = {
      nic0 = {
        match       = { name = "en*" }
        addresses   = ["${local.vm_ip}/24"]
        routes      = [{ to = "default", via = local.gateway }]
        nameservers = { addresses = [local.gateway] }
      }
    }
  })
}

resource "libvirt_network" "team" {
  name      = var.team
  mode      = "nat"
  domain    = "${var.team}.sandbox.lan"
  addresses = [local.subnet]

  dhcp {
    enabled = false # static addressing via cloud-init, so the IP is known before boot
  }

  dns {
    enabled = true
  }
}

# Copy of the base image owned by this team (removed again on destroy).
resource "libvirt_volume" "base" {
  name   = "${var.team}-base"
  pool   = var.pool
  source = var.base_image
  format = "qcow2"
}

resource "libvirt_volume" "root" {
  name           = "${var.team}-root"
  pool           = var.pool
  base_volume_id = libvirt_volume.base.id
  size           = var.vm_disk_gb * 1024 * 1024 * 1024
  format         = "qcow2"
}

resource "libvirt_cloudinit_disk" "init" {
  name           = "${var.team}-init.iso"
  pool           = var.pool
  user_data      = local.user_data
  network_config = local.network_config
}

resource "libvirt_domain" "vm" {
  name   = "${var.team}-vm"
  memory = var.vm_memory_mb
  vcpu   = var.vm_vcpus

  cloudinit = libvirt_cloudinit_disk.init.id

  network_interface {
    network_id = libvirt_network.team.id
  }

  disk {
    volume_id = libvirt_volume.root.id
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  graphics {
    type        = "spice"
    listen_type = "none"
  }
}
