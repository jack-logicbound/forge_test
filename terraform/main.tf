# Ownership model under test:
#   Forge      -> creates and configures the app droplet (server stack, sites, deploys, audit log),
#                 driven from forge.tf through the laravelforge provider
#   Terraform  -> VPC, DB droplet, cloud firewalls, Cloudflare Tunnel, DNS, Access
# Terraform never creates or modifies the app droplet directly in DigitalOcean; it looks
# the Forge-created droplet up by name to attach firewalls and database access.

resource "digitalocean_vpc" "lab" {
  name   = "${var.forge_server_name}-vpc"
  region = var.region
}

data "digitalocean_droplet" "app" {
  # With manage_forge, the name comes from the Forge server resource, so this lookup
  # waits until Forge has created the droplet. If Forge is slow to create it, re-run apply.
  name = var.manage_forge ? laravelforge_servers.app[0].name : var.forge_server_name
}

locals {
  app_private_ip = data.digitalocean_droplet.app.ipv4_address_private
  # Hand-made Forge servers may land in the region's default VPC; follow the app droplet.
  vpc_uuid   = var.manage_forge ? digitalocean_vpc.lab.id : data.digitalocean_droplet.app.vpc_uuid
  backups_on = var.backup_bucket != "" && var.backup_age_recipient != ""
}

# ================================================================ database droplet
resource "random_password" "db" {
  length  = 32
  special = false
}

resource "random_password" "redis" {
  length  = 32
  special = false
}

resource "digitalocean_droplet" "db" {
  name     = "${var.forge_server_name}-db"
  image    = var.db_image
  size     = var.db_size
  region   = var.region
  vpc_uuid = local.vpc_uuid # same private network as the Forge droplet
  ssh_keys = var.db_ssh_key_fingerprints
  tags     = ["astra-lab", "db"]

  monitoring = true

  user_data = templatefile("${path.module}/cloud-init/db.yaml.tftpl", {
    app_private_ip    = local.app_private_ip
    db_name           = var.db_name
    db_user           = var.db_user
    db_password       = random_password.db.result
    redis_password    = random_password.redis.result
    backups_on        = local.backups_on
    backup_bucket     = var.backup_bucket
    spaces_region     = var.region
    spaces_access_key = var.spaces_access_key
    spaces_secret_key = var.spaces_secret_key
    age_recipient     = var.backup_age_recipient
  })

  lifecycle {
    # user_data only runs at first boot; changing it would rebuild the DB. Rebuild deliberately.
    ignore_changes = [user_data]
  }
}

# ================================================================ cloud firewalls
resource "digitalocean_firewall" "app" {
  name        = "${var.forge_server_name}-app"
  droplet_ids = [data.digitalocean_droplet.app.id]

  # SSH: Forge's published IPs only (+ your IP during setup)
  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = concat(var.forge_ssh_cidrs, var.admin_ssh_cidrs)
  }

  # Web: open during setup; closed once Cloudflare Tunnel carries all traffic (public_web = false)
  dynamic "inbound_rule" {
    for_each = var.public_web ? ["80", "443"] : []
    content {
      protocol         = "tcp"
      port_range       = inbound_rule.value
      source_addresses = ["0.0.0.0/0", "::/0"]
    }
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

resource "digitalocean_firewall" "db" {
  name        = "${var.forge_server_name}-db"
  droplet_ids = [digitalocean_droplet.db.id]

  # MySQL and Redis/Valkey: only from the app droplet
  inbound_rule {
    protocol           = "tcp"
    port_range         = "3306"
    source_droplet_ids = [data.digitalocean_droplet.app.id]
  }
  inbound_rule {
    protocol           = "tcp"
    port_range         = "6379"
    source_droplet_ids = [data.digitalocean_droplet.app.id]
  }

  # SSH: only from your admin IPs (empty list = no SSH at all; use the DO console as break-glass)
  dynamic "inbound_rule" {
    for_each = length(var.admin_ssh_cidrs) > 0 ? [1] : []
    content {
      protocol         = "tcp"
      port_range       = "22"
      source_addresses = var.admin_ssh_cidrs
    }
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}
