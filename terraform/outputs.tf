output "vm_ip" {
  value = local.vm_ip
}

output "vm_name" {
  value = libvirt_domain.vm.name
}

output "nomad_namespace" {
  value = nomad_namespace.team.name
}

output "nomad_token" {
  value     = nomad_acl_token.team.secret_id
  sensitive = true
}
