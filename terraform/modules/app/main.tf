# Ownership model:
#   Forge      -> creates and configures the app droplet (server stack, site, deploys, audit log),
#                 driven from forge.tf through the laravelforge provider
#   Terraform  -> the app's GitHub repo settings, DB droplet, cloud firewalls, Cloudflare
# Terraform never creates the app droplet directly in DigitalOcean; it looks the Forge-created
# droplet up by name to attach firewalls and database access.

locals {
  repo_name     = coalesce(var.repo_name, var.name)
  repo_fullname = "${var.platform.github_owner}/${local.repo_name}"
  db_name       = replace(var.name, "-", "_")
  isolated_user = substr(replace(var.name, "-", ""), 0, 16)

  backups_on = var.platform.backup_bucket != "" && var.platform.backup_age_recipient != ""

  app_private_ip = data.digitalocean_droplet.app.ipv4_address_private
  # Hand-made Forge servers may land in the region's default VPC; follow the app droplet.
  vpc_uuid = var.platform.manage_forge ? var.platform.vpc_id : data.digitalocean_droplet.app.vpc_uuid
}

data "digitalocean_droplet" "app" {
  # With manage_forge the name comes from the Forge server resource, so this lookup waits for
  # Forge to create the droplet. If Forge is still provisioning, run apply again.
  name = var.platform.manage_forge ? laravelforge_servers.app[0].name : var.name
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
  name       = "${var.name}-db"
  image      = var.db_image
  size       = var.db_size
  region     = var.platform.region
  vpc_uuid   = local.vpc_uuid
  ssh_keys   = var.platform.db_ssh_key_fingerprints
  tags       = [var.name, "db"]
  monitoring = true

  user_data = templatefile("${path.module}/cloud-init/db.yaml.tftpl", {
    app_private_ip    = local.app_private_ip
    db_name           = local.db_name
    db_user           = local.db_name
    db_password       = random_password.db.result
    redis_password    = random_password.redis.result
    backups_on        = local.backups_on
    backup_bucket     = var.platform.backup_bucket
    backup_prefix     = "db/${var.name}"
    spaces_region     = var.platform.region
    spaces_access_key = var.backup_credentials.access_key
    spaces_secret_key = var.backup_credentials.secret_key
    age_recipient     = var.platform.backup_age_recipient
  })

  lifecycle {
    # user_data only runs at first boot; changing it would rebuild the DB. Rebuild deliberately.
    ignore_changes = [user_data]
  }
}

# ================================================================ cloud firewalls
resource "digitalocean_firewall" "app" {
  name        = "${var.name}-app"
  droplet_ids = [data.digitalocean_droplet.app.id]

  # SSH: Forge's published IPs only (+ admin IPs during setup)
  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = concat(var.platform.forge_ssh_cidrs, var.platform.admin_ssh_cidrs)
  }

  # Web: open during setup; closed once the tunnel carries all traffic (public_web = false)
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
  name        = "${var.name}-db"
  droplet_ids = [digitalocean_droplet.db.id]

  # MySQL and Redis/Valkey: only from this app's droplet (other apps in the VPC can't reach it)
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

  # SSH: admin IPs only (empty list = no SSH; the DO console is break-glass)
  dynamic "inbound_rule" {
    for_each = length(var.platform.admin_ssh_cidrs) > 0 ? [1] : []
    content {
      protocol         = "tcp"
      port_range       = "22"
      source_addresses = var.platform.admin_ssh_cidrs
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
