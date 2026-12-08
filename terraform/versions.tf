terraform {
  required_version = ">= 1.6"

  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "~> 2.40"
    }
    cloudflare = {
      # Pinned to v4: v5 renamed most Zero Trust resources. Upgrade deliberately.
      source  = "cloudflare/cloudflare"
      version = "~> 4.40"
    }
    laravelforge = {
      # Community provider (madewithlove), Forge organisation API. See forge.tf for status.
      # The registry currently serves 1.0.0; 1.0.1-1.1.0 (site import fixes) are on GitHub
      # releases only. "~> 1.0" picks them up once they reach the registry.
      source  = "madewithlove/laravelforge"
      version = "~> 1.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Lab: local state. It contains secrets (DB passwords, tunnel token), so it is
  # gitignored. For anything beyond the lab use a locked remote backend.
}

provider "digitalocean" {
  token = var.do_token
}

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

provider "laravelforge" {
  api_token = var.forge_api_token
}
