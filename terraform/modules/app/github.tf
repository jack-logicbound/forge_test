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

# The standard pipeline, written once at creation. Later changes to it roll out to each app as
# normal PRs (main is protected, so Terraform can't push to it afterwards). Central enforcement of
# a workflow across repos needs GitHub Enterprise rulesets.
resource "github_repository_file" "ci" {
  repository          = github_repository.app.name
  branch              = var.branch
  file                = ".github/workflows/ci.yml"
  content             = var.platform.ci_workflow
  commit_message      = "Add standard CI pipeline (from the infrastructure repo)"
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

resource "github_actions_environment_secret" "forge_deploy_url" {
  count           = var.platform.manage_forge ? 1 : 0
  repository      = github_repository.app.name
  environment     = github_repository_environment.production.environment
  secret_name     = "FORGE_DEPLOY_URL"
  plaintext_value = laravelforge_sites.app[0].deployment_url
}

resource "github_actions_environment_variable" "app_hostname" {
  repository    = github_repository.app.name
  environment   = github_repository_environment.production.environment
  variable_name = "APP_HOSTNAME"
  value         = var.hostname
}
