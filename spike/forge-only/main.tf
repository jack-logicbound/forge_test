# Spike: can Terraform create, manage and deploy Forge resources? Forge provider only.
# Creates a VPC, a server (Forge builds the droplet), a site and a queue worker; deploy.sh then
# writes the .env and deploys through Forge's API.
#
# Runs from GitHub Actions as one shot: .github/workflows/forge-spike.yml creates everything,
# deploys, checks drift and in-place changes, then always destroys. Needs the patched provider
# (released versions can't create servers; see provider-patch/). Destroy deletes the server and
# its droplet; the VPC stays (Forge's API can't delete VPCs) and the next run adopts it.

terraform {
  required_version = ">= 1.6"
  required_providers {
    laravelforge = {
      source  = "madewithlove/laravelforge"
      version = "~> 1.0"
    }
  }

  # Local state: the spike runs create -> test -> destroy in one GitHub Actions run, so state only
  # needs to live for that run. The full GitOps setup needs a remote backend.
}

variable "forge_api_token" {
  type      = string
  sensitive = true
}

variable "organization" {
  type    = string
  default = "jack-bfh"
}

variable "credential_id" {
  description = "Forge's DigitalOcean credential (My Team)."
  type        = string
  default     = "333356"
}

variable "region" {
  type    = string
  default = "syd1"
}

variable "size" {
  type    = string
  default = "s-1vcpu-1gb"
}

variable "repository" {
  description = "Laravel repo for the test site. Use one Forge's GitHub connection administers (e.g. your fork of laravel/laravel): site updates and push-to-deploy return HTTP 500 for repos Forge can't add a webhook to."
  type        = string
  default     = "laravel/laravel"
}

variable "branch" {
  description = "Must exist in the repository (a fork copies only the default branch unless told otherwise)."
  type        = string
  default     = "13.x"
}

variable "push_to_deploy" {
  description = "Flip in Forge's UI to test drift; flip here to test updates."
  type        = bool
  default     = false
}

variable "queue_workers" {
  description = "Change to test an in-place update of a Forge resource."
  type        = number
  default     = 1
}

provider "laravelforge" {
  api_token = var.forge_api_token
}

# ---------------------------------------------------------------- baseline hardening, run by Forge
resource "laravelforge_recipes" "baseline" {
  organization = var.organization
  name         = "spike-baseline"
  user         = "root"
  script       = file("${path.module}/../../forge/recipe-baseline.sh")
}

# ---------------------------------------------------------------- private network (Forge requires one for DO)
# Created through Forge. Forge's API can't delete VPCs, so destroy leaves it in DigitalOcean
# (empty VPCs are free; delete it there by hand).
resource "laravelforge_region_vpcs" "spike" {
  organization = var.organization
  credential   = tonumber(var.credential_id)
  region       = var.region
  name         = "astra-spike-vpc"
}

# ---------------------------------------------------------------- the server: Forge creates the droplet
resource "laravelforge_servers" "spike" {
  organization   = var.organization
  name           = "astra-spike"
  type           = "web" # nginx + PHP, no local database (the DB lives on its own droplet)
  cloud_provider = "ocean2"
  credential_id  = var.credential_id
  ubuntu_version = "24.04"
  php_version    = "php84"
  recipe_id      = laravelforge_recipes.baseline.id # baseline hardening runs at provisioning

  ocean2 = {
    region_id = var.region
    size_id   = var.size
    vpc_uuid  = laravelforge_region_vpcs.spike.vpc_id
  }
}

# Forge provisions in the background (10-15 minutes). Wait until it reports the server ready
# before creating anything on it; fail fast with Forge's log if provisioning breaks.
# wait-ready.sh reads FORGE_API_TOKEN from the environment (set it alongside
# TF_VAR_forge_api_token), so its progress lines aren't hidden as sensitive output.
resource "terraform_data" "server_ready" {
  triggers_replace = [laravelforge_servers.spike.id]

  provisioner "local-exec" {
    command = "bash ${path.module}/wait-ready.sh ${var.organization} ${laravelforge_servers.spike.id}"
  }
}

# ---------------------------------------------------------------- the site
resource "laravelforge_sites" "spike" {
  organization = var.organization
  server       = tostring(laravelforge_servers.spike.id)
  type         = "laravel"
  # Forge requires a name even for on-forge domains; a reserved test domain avoids DNS. The
  # deploy check reaches the site through the server's IP with this Host header.
  name        = "astra-spike.example.com"
  domain_mode = "custom"
  # Required by Forge for custom domains (not marked required in its spec).
  www_redirect_type         = "none" # from-www | to-www | none
  allow_wildcard_subdomains = "false"
  # Forge recorded API-created sites as app_type "Custom" and served the repo root, so /up
  # returned "No input file specified." Set Laravel's public directory explicitly.
  web_directory = "/public"

  source_control_provider       = "github"
  repository                    = var.repository
  branch                        = var.branch
  php_version                   = "php84"
  install_composer_dependencies = true
  zero_downtime_deployments     = true
  push_to_deploy                = var.push_to_deploy
  # Finding 2: Forge's API only runs workers as root or forge, so an isolated site user can't
  # have workers managed as code. With one app per server, isolation adds little: run as forge.
  is_isolated = false

  depends_on = [terraform_data.server_ready]
}

# ---------------------------------------------------------------- a queue worker, as code
resource "laravelforge_background_processes" "queue" {
  organization = var.organization
  server       = laravelforge_servers.spike.id
  name         = "queue-worker"
  user         = "forge"
  directory    = "/home/forge/${laravelforge_sites.spike.name}/current"
  command      = "php artisan queue:work --sleep=3 --tries=3 --max-time=3600"
  processes    = var.queue_workers
}

output "server_id" {
  value = laravelforge_servers.spike.id
}

output "server_ip" {
  value = laravelforge_servers.spike.ip_address
}

output "server_ready" {
  value = laravelforge_servers.spike.is_ready
}

output "site_id" {
  value = laravelforge_sites.spike.id
}

output "site_name" {
  value = laravelforge_sites.spike.name
}
