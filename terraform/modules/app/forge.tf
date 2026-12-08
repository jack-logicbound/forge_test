# Forge, as code, via the community provider madewithlove/laravelforge (Forge organisation API).
# Forge still creates and manages the droplet; Terraform drives Forge, so servers and sites get
# plan/diff/drift like everything else.
#
# Provider status (v1.1.0): recipes, firewall rules and databases are live-tested by its author;
# servers and sites "may need refinement against real responses". Validating that is part of
# the lab. Fallback: platform.manage_forge = false, create the server and site in Forge by hand
# (server named after the app) and Terraform only looks the droplet up.

resource "laravelforge_servers" "app" {
  count          = var.platform.manage_forge ? 1 : 0
  organization   = var.platform.forge_organization
  name           = var.name
  type           = "web" # nginx + PHP only: an "app" server would also install MySQL/Redis locally
  cloud_provider = "ocean2"
  credential_id  = var.platform.forge_do_credential_id
  ubuntu_version = var.ubuntu_version
  php_version    = var.php_version
  recipe_id      = var.platform.baseline_recipe_id # baseline hardening runs at provisioning

  ocean2 = {
    region_id = var.platform.region
    size_id   = var.server_size
    vpc_uuid  = var.platform.vpc_id
  }
}

# Deploys come from the app repo's CI (after checks pass), not on push.
resource "laravelforge_sites" "app" {
  count        = var.platform.manage_forge ? 1 : 0
  organization = var.platform.forge_organization
  server       = tostring(laravelforge_servers.app[0].id)
  type         = "laravel"
  name         = var.hostname

  source_control_provider       = "github"
  repository                    = github_repository.app.full_name # repo exists before Forge clones it
  branch                        = var.branch
  php_version                   = var.php_version
  install_composer_dependencies = true
  zero_downtime_deployments     = true
  push_to_deploy                = false
  is_isolated                   = true
  isolated_user                 = local.isolated_user

  depends_on = [github_repository_file.ci]
}

# ---------------------------------------------------------------- Cloudflare Tunnel connector
# Lab trade-off: the tunnel token sits in this Forge recipe and in Terraform state.
# For production, install it from a secret store instead.
resource "laravelforge_recipes" "tunnel" {
  count        = var.platform.manage_forge && var.install_tunnel ? 1 : 0
  organization = var.platform.forge_organization
  name         = "cloudflared-tunnel-${var.name}"
  user         = "root"
  script       = <<-EOT
    #!/bin/bash
    set -e
    cloudflared service uninstall >/dev/null 2>&1 || true
    cloudflared service install ${cloudflare_zero_trust_tunnel_cloudflared.app.tunnel_token}
    systemctl enable --now cloudflared
    echo "cloudflared tunnel installed"
  EOT
}

resource "laravelforge_recipe_runs" "tunnel" {
  count        = var.platform.manage_forge && var.install_tunnel ? 1 : 0
  organization = var.platform.forge_organization
  recipe       = laravelforge_recipes.tunnel[0].id
  servers      = [laravelforge_servers.app[0].id]

  lifecycle {
    replace_triggered_by = [laravelforge_recipes.tunnel[0]]
  }
}
