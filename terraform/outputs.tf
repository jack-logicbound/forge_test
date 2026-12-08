output "app_droplet" {
  value = {
    id         = data.digitalocean_droplet.app.id
    public_ip  = data.digitalocean_droplet.app.ipv4_address
    private_ip = local.app_private_ip
    vpc_uuid   = data.digitalocean_droplet.app.vpc_uuid
  }
}

output "db_private_ip" {
  description = "Use as DB_HOST and REDIS_HOST in the app's .env."
  value       = digitalocean_droplet.db.ipv4_address_private
}

output "db_password" {
  value     = random_password.db.result
  sensitive = true
}

output "redis_password" {
  value     = random_password.redis.result
  sensitive = true
}

output "tunnel_token" {
  description = "Installed on the app server by the Forge recipe when install_tunnel = true."
  value       = cloudflare_zero_trust_tunnel_cloudflared.app.tunnel_token
  sensitive   = true
}

output "forge_deploy_url" {
  description = "Forge deploy trigger URL for the site; store as the FORGE_DEPLOY_URL secret in GitHub (manage_forge only)."
  value       = var.manage_forge ? laravelforge_sites.app[0].deployment_url : null
  sensitive   = true
}

output "forge_server" {
  value = var.manage_forge ? {
    id         = laravelforge_servers.app[0].id
    is_ready   = laravelforge_servers.app[0].is_ready
    ip_address = laravelforge_servers.app[0].ip_address
  } : null
}

output "env_snippet" {
  description = "Paste into the site's .env (or env/app.env for the sync script)."
  value       = <<-EOT
    DB_CONNECTION=mysql
    DB_HOST=${digitalocean_droplet.db.ipv4_address_private}
    DB_PORT=3306
    DB_DATABASE=${var.db_name}
    DB_USERNAME=${var.db_user}
    DB_PASSWORD=<terraform output -raw db_password>
    REDIS_HOST=${digitalocean_droplet.db.ipv4_address_private}
    REDIS_PASSWORD=<terraform output -raw redis_password>
    REDIS_PORT=6379
  EOT
}
