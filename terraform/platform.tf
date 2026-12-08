# Shared by every app: one VPC, the baseline hardening recipe, and the settings each app
# module receives as `platform`.

resource "digitalocean_vpc" "platform" {
  name   = "${var.platform_name}-vpc"
  region = var.region
}

resource "laravelforge_recipes" "baseline" {
  count        = var.manage_forge ? 1 : 0
  organization = var.forge_organization
  name         = "baseline-hardening"
  user         = "root"
  script       = file("${path.module}/../forge/recipe-baseline.sh")
}

locals {
  platform = {
    manage_forge            = var.manage_forge
    forge_organization      = var.forge_organization
    forge_do_credential_id  = var.forge_do_credential_id
    baseline_recipe_id      = var.manage_forge ? laravelforge_recipes.baseline[0].id : null
    region                  = var.region
    vpc_id                  = digitalocean_vpc.platform.id
    forge_ssh_cidrs         = var.forge_ssh_cidrs
    admin_ssh_cidrs         = var.admin_ssh_cidrs
    db_ssh_key_fingerprints = var.db_ssh_key_fingerprints
    cloudflare_account_id   = var.cloudflare_account_id
    cloudflare_zone_id      = var.cloudflare_zone_id
    admin_emails            = var.admin_emails
    github_owner            = var.github_owner
    ci_files = {
      ".github/workflows/ci.yml"        = file("${path.module}/../app-ci/ci.yml")
      ".github/scripts/forge-deploy.sh" = file("${path.module}/../app-ci/forge-deploy.sh")
    }
    backup_bucket        = var.backup_bucket
    backup_age_recipient = var.backup_age_recipient
  }

  backup_credentials = {
    access_key = var.spaces_access_key
    secret_key = var.spaces_secret_key
  }
}
