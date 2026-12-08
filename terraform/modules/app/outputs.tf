output "summary" {
  description = "Non-secret facts about the app."
  value = {
    repo         = github_repository.app.html_url
    hostname     = var.hostname
    ssh_hostname = var.ssh_hostname
    forge_server = var.platform.manage_forge ? laravelforge_servers.app[0].id : null
    app_droplet = {
      id         = data.digitalocean_droplet.app.id
      public_ip  = data.digitalocean_droplet.app.ipv4_address
      private_ip = local.app_private_ip
    }
    db_droplet = {
      public_ip  = digitalocean_droplet.db.ipv4_address
      private_ip = digitalocean_droplet.db.ipv4_address_private
    }
    backups = local.backups_on ? "${var.platform.backup_bucket}/db/${var.name}" : "off"
  }
}

output "env_snippet" {
  description = "Paste into the site's environment in Forge (passwords from the secrets output)."
  value       = <<-EOT
    DB_CONNECTION=mysql
    DB_HOST=${digitalocean_droplet.db.ipv4_address_private}
    DB_PORT=3306
    DB_DATABASE=${local.db_name}
    DB_USERNAME=${local.db_name}
    DB_PASSWORD=<db_password>
    REDIS_HOST=${digitalocean_droplet.db.ipv4_address_private}
    REDIS_PASSWORD=<redis_password>
    REDIS_PORT=6379
  EOT
}

output "secrets" {
  value = {
    db_password      = random_password.db.result
    redis_password   = random_password.redis.result
    tunnel_token     = cloudflare_zero_trust_tunnel_cloudflared.app.tunnel_token
    forge_deploy_url = var.platform.manage_forge ? laravelforge_sites.app[0].deployment_url : null
  }
  sensitive = true
}
