# The app's GitHub repo, created already secured and wired to deploy:
# standard CI pipeline, protected main, a production environment limited to main, and the
# Forge deploy URL as an environment secret. Developers never configure any of this by hand.
#
# Existing repos: bring them in with `terraform import module.<app>.github_repository.app <name>`.

resource "github_repository" "app" {
  name        = local.repo_name
  description = "${var.name}: managed by the infrastructure repo"
  visibility  = var.repo_visibility

  has_issues             = true
  has_wiki               = false
  has_projects           = false
  allow_merge_commit     = false
  allow_rebase_merge     = false
  allow_squash_merge     = true
  delete_branch_on_merge = true

  # Archive rather than delete on destroy: code is never lost by a bad apply.
  archive_on_destroy = true

  auto_init = var.template_repository == ""

  dynamic "template" {
    for_each = var.template_repository == "" ? [] : [var.template_repository]
    content {
      owner      = split("/", template.value)[0]
      repository = split("/", template.value)[1]
    }
  }

  lifecycle {
    # Only matter at creation; ignoring them keeps imported repos from being recreated.
    ignore_changes = [template, auto_init]
  }
}

resource "github_repository_vulnerability_alerts" "app" {
  repository = github_repository.app.name
  enabled    = true # Dependabot alerts
}

# The standard pipeline and deploy script, written once at creation. Later changes roll out to
# each app as normal PRs (main is protected, so Terraform can't push to it afterwards). Central
# enforcement of a workflow across repos needs GitHub Enterprise rulesets.
resource "github_repository_file" "ci" {
  for_each            = var.platform.ci_files
  repository          = github_repository.app.name
  branch              = var.branch
  file                = each.key
  content             = each.value
  commit_message      = "Add ${each.key} (from the infrastructure repo)"
  overwrite_on_create = true

  lifecycle {
    ignore_changes = [content, commit_message]
  }
}

resource "github_repository_ruleset" "main" {
  name        = "protect-main"
  repository  = github_repository.app.name
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    deletion         = true
    non_fast_forward = true

    pull_request {
      required_approving_review_count = var.required_approvals
      dismiss_stale_reviews_on_push   = true
      require_last_push_approval      = var.required_approvals > 0
    }

    required_status_checks {
      strict_required_status_checks_policy = true

      dynamic "required_check" {
        for_each = var.required_checks
        content {
          context = required_check.value
        }
      }
    }
  }

  # The CI file goes in before main is locked down.
  depends_on = [github_repository_file.ci]
}

# ---------------------------------------------------------------- production environment (deploy gate)
resource "github_repository_environment" "production" {
  repository  = github_repository.app.name
  environment = "production"

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "main" {
  repository     = github_repository.app.name
  environment    = github_repository_environment.production.environment
  branch_pattern = var.branch
}

# ---------------------------------------------------------------- deploy settings
# The deploy job writes the .env and deploys through Forge's API (app-ci/forge-deploy.sh).
locals {
  deploy_vars = merge(
    { APP_HOSTNAME = var.hostname },
    var.platform.manage_forge ? {
      FORGE_ORG       = var.platform.forge_organization
      FORGE_SERVER_ID = tostring(laravelforge_servers.app[0].id)
      FORGE_SITE_ID   = tostring(laravelforge_sites.app[0].id)
    } : {}
  )
}

resource "github_actions_environment_variable" "deploy" {
  for_each      = local.deploy_vars
  repository    = github_repository.app.name
  environment   = github_repository_environment.production.environment
  variable_name = each.key
  value         = each.value
}

resource "github_actions_environment_secret" "forge_api_token" {
  repository      = github_repository.app.name
  environment     = github_repository_environment.production.environment
  secret_name     = "FORGE_API_TOKEN"
  plaintext_value = var.forge_ci_token
}

# ---------------------------------------------------------------- .env values Terraform owns
# Every ENV_* secret or variable in the production environment becomes a line in the site's
# .env on each deploy. Terraform sets the infrastructure ones below; developers add their own
# (ENV_STRIPE_SECRET, ENV_MAIL_MAILER, ...) in the repo's Settings -> Environments -> production.
# Don't reuse these names by hand: the next apply overwrites them.
resource "random_password" "app_key" {
  length  = 32 # Laravel accepts a raw 32-character key for AES-256-CBC
  special = false
}

locals {
  env_vars = {
    ENV_APP_NAME         = var.name
    ENV_APP_ENV          = "production"
    ENV_APP_DEBUG        = "false"
    ENV_APP_URL          = "https://${var.hostname}"
    ENV_DB_CONNECTION    = "mysql"
    ENV_DB_HOST          = digitalocean_droplet.db.ipv4_address_private
    ENV_DB_PORT          = "3306"
    ENV_DB_DATABASE      = local.db_name
    ENV_DB_USERNAME      = local.db_name
    ENV_REDIS_HOST       = digitalocean_droplet.db.ipv4_address_private
    ENV_REDIS_PORT       = "6379"
    ENV_SESSION_DRIVER   = "redis"
    ENV_CACHE_STORE      = "redis"
    ENV_QUEUE_CONNECTION = "redis"
  }

  # Keys are listed separately so for_each never iterates over sensitive values.
  env_secret_names = concat(["ENV_DB_PASSWORD", "ENV_REDIS_PASSWORD"], var.manage_app_key ? ["ENV_APP_KEY"] : [])
  env_secret_values = {
    ENV_DB_PASSWORD    = random_password.db.result
    ENV_REDIS_PASSWORD = random_password.redis.result
    ENV_APP_KEY        = random_password.app_key.result
  }
}

resource "github_actions_environment_variable" "env" {
  for_each      = local.env_vars
  repository    = github_repository.app.name
  environment   = github_repository_environment.production.environment
  variable_name = each.key
  value         = each.value
}

resource "github_actions_environment_secret" "env" {
  for_each        = toset(local.env_secret_names)
  repository      = github_repository.app.name
  environment     = github_repository_environment.production.environment
  secret_name     = each.key
  plaintext_value = local.env_secret_values[each.key]
}
