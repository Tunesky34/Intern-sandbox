terraform {
  required_version = ">= 1.5.0"

  backend "local" {}

  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "~> 0.7.6" # 0.8.x is a rewrite with a different schema - stay on 0.7
    }
    nomad = {
      source  = "hashicorp/nomad"
      version = "~> 2.0"
    }
  }
}

provider "libvirt" {
  uri = var.libvirt_uri
}

# Address and management token come from NOMAD_ADDR / NOMAD_TOKEN (exported from config.env).
provider "nomad" {}
