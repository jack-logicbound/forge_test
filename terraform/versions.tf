terraform {
  required_version = ">= 1.10" # S3 backend use_lockfile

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
      # Community provider (madewithlove), Forge organisation API. See modules/app/forge.tf.
      # The registry currently serves 1.0.0; 1.0.1-1.1.0 (site import fixes) are on GitHub
      # releases only. "~> 1.0" picks them up once they reach the registry.
      source  = "madewithlove/laravelforge"
      version = "~> 1.0"
    }
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Shared, locked state in a private Spaces bucket, so your laptop and CI see the same thing.
  # Settings in backend.hcl; credentials from AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY
  # (a Spaces key). terraform init -backend-config=backend.hcl
  backend "s3" {}
}

# Tokens come from TF_VAR_* environment variables (1Password locally, GitHub secrets in CI),
# never from files in the repo. See secrets.env.
provider "digitalocean" {
  token = var.do_token
}

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

provider "laravelforge" {
  api_token = var.forge_api_token
}

provider "github" {
  owner = var.github_owner # token from GITHUB_TOKEN
}
