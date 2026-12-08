# Lean edge: Cloudflare Tunnel (no inbound web on the droplet) + Zero Trust Access for SSH and
# admin dashboards. Cloudflare provider v4 resource names.

resource "random_id" "tunnel_secret" {
  byte_length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "app" {
  account_id = var.platform.cloudflare_account_id
  name       = "${var.name}-tunnel"
  secret     = random_id.tunnel_secret.b64_std
  config_src = "cloudflare" # ingress rules managed here, not on the server
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "app" {
  account_id = var.platform.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.app.id

  config {
    # Forge's nginx site answers on port 80 for the hostname; TLS terminates at Cloudflare.
    ingress_rule {
      hostname = var.hostname
      service  = "http://localhost:80"
    }
    ingress_rule {
      hostname = var.ssh_hostname
      service  = "ssh://localhost:22"
    }
    ingress_rule {
      service = "http_status:404"
    }
  }
}

resource "cloudflare_record" "app" {
  zone_id = var.platform.cloudflare_zone_id
  name    = var.hostname
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.app.id}.cfargotunnel.com"
  proxied = true
}

resource "cloudflare_record" "ssh" {
  zone_id = var.platform.cloudflare_zone_id
  name    = var.ssh_hostname
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.app.id}.cfargotunnel.com"
  proxied = true
}

# ---------------------------------------------------------------- Access: SSH
resource "cloudflare_zero_trust_access_application" "ssh" {
  zone_id          = var.platform.cloudflare_zone_id
  name             = "${var.name} SSH"
  domain           = var.ssh_hostname
  type             = "self_hosted"
  session_duration = "12h"
}

resource "cloudflare_zero_trust_access_policy" "ssh" {
  zone_id        = var.platform.cloudflare_zone_id
  application_id = cloudflare_zero_trust_access_application.ssh.id
  name           = "Admins"
  precedence     = 1
  decision       = "allow"

  include {
    email = var.platform.admin_emails
  }
}

# ---------------------------------------------------------------- Access: admin dashboards
resource "cloudflare_zero_trust_access_application" "admin_paths" {
  for_each         = toset(var.protected_paths)
  zone_id          = var.platform.cloudflare_zone_id
  name             = "${var.name} /${each.value}"
  domain           = "${var.hostname}/${each.value}"
  type             = "self_hosted"
  session_duration = "12h"
}

resource "cloudflare_zero_trust_access_policy" "admin_paths" {
  for_each       = toset(var.protected_paths)
  zone_id        = var.platform.cloudflare_zone_id
  application_id = cloudflare_zero_trust_access_application.admin_paths[each.value].id
  name           = "Admins"
  precedence     = 1
  decision       = "allow"

  include {
    email = var.platform.admin_emails
  }
}
