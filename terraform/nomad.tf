# Nomad namespace + ACL policy + client token, scoped to this team only.

resource "nomad_namespace" "team" {
  name        = var.team
  description = "Intern sandbox for ${var.team} (managed by intern-sandbox; do not edit by hand)"
}

resource "nomad_acl_policy" "team" {
  name        = var.team
  description = "Full access to namespace ${var.team}, read-only node info, nothing else"

  rules_hcl = <<-EOT
    namespace "${var.team}" {
      policy       = "write"
      capabilities = ["alloc-exec", "alloc-lifecycle"]
    }
    node {
      policy = "read"
    }
  EOT

  depends_on = [nomad_namespace.team]
}

resource "nomad_acl_token" "team" {
  name     = "${var.team}-token"
  type     = "client"
  policies = [nomad_acl_policy.team.name]
  global   = false
}
