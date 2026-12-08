# Forge, as code, via the community provider madewithlove/laravelforge (v1.x, Forge
# organisation API). Forge still creates and manages the droplet; Terraform drives Forge,
# so servers and sites get plan/diff/drift like everything else.
#
# Provider status (v1.1.0): recipes, firewall rules and databases are live-tested by the
# author; servers and sites "may need refinement against real responses". Validating that
# is part of this lab. If it misbehaves, set manage_forge = false: create the server and
# site in Forge by hand and Terraform only looks the droplet up by name.

# ---------------------------------------------------------------- baseline recipe (runs at provisioning)
resource "laravelforge_recipes" "baseline" {
  count        = var.manage_forge ? 1 : 0
  organization = var.forge_organization
  name         = "baseline-hardening"
  user         = "root"
  script       = file("${path.module}/../forge/recipe-baseline.sh")
}

# ---------------------------------------------------------------- app server: Forge creates the droplet in our VPC
resource "laravelforge_servers" "app" {
  count          = var.manage_forge ? 1 : 0
  organization   = var.forge_organization
  name           = var.forge_server_name
  type           = "app"
  cloud_provider = "ocean2"
  credential_id  = var.forge_do_credential_id
  ubuntu_version = var.forge_ubuntu_version
  php_version    = var.forge_php_version
  recipe_id      = laravelforge_recipes.baseline[0].id

  ocean2 = {
    region_id = var.region
    size_id   = var.forge_server_size
    vpc_uuid  = digitalocean_vpc.lab.id
  }
}

# ---------------------------------------------------------------- site: deploys come from CI, not on push
resource "laravelforge_sites" "app" {
  count        = var.manage_forge ? 1 : 0
  organization = var.forge_organization
  server       = tostring(laravelforge_servers.app[0].id)
  type         = "laravel"
  name         = var.app_hostname

  source_control_provider       = "github"
  repository                    = var.app_repository
  branch                        = var.app_branch
  php_version                   = var.forge_php_version
  install_composer_dependencies = true
  zero_downtime_deployments     = true
  push_to_deploy                = false # CI triggers deploys after the checks pass
  is_isolated                   = true  # Forge website isolation: own system user
  isolated_user                 = var.forge_isolated_user
}

# ---------------------------------------------------------------- Cloudflare Tunnel connector (step 4)
# Lab trade-off: the tunnel token sits in this Forge recipe and in Terraform state.
# Fine for a lab; for production, install it from a secret store instead.
resource "laravelforge_recipes" "tunnel" {
  count        = var.manage_forge && var.install_tunnel ? 1 : 0
  organization = var.forge_organization
  name         = "cloudflared-tunnel-${var.forge_server_name}"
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
  count        = var.manage_forge && var.install_tunnel ? 1 : 0
  organization = var.forge_organization
  recipe       = laravelforge_recipes.tunnel[0].id
  servers      = [laravelforge_servers.app[0].id]

  lifecycle {
    replace_triggered_by = [laravelforge_recipes.tunnel[0]]
  }
}
