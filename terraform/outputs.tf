output "vm_ip" {
  value = local.vm_ip
}

output "vm_name" {
  value = libvirt_domain.vm.name
}

output "nomad_namespace" {
  value = nomad_namespace.team.name
}

output "nomad_token_accessor" {
  description = "Non-secret accessor used to retrieve the team token during provisioning"
  value       = nomad_acl_token.team.accessor_id
}
