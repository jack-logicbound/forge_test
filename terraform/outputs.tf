locals {
  apps = {
    lab = module.lab
  }
}

output "apps" {
  description = "Per app: repo, hostnames, droplets, backups."
  value       = { for k, m in local.apps : k => m.summary }
}

output "env_snippets" {
  description = "Per app .env lines for Forge. terraform output -json env_snippets | jq -r .lab"
  value       = { for k, m in local.apps : k => m.env_snippet }
}

output "app_secrets" {
  description = "Per app DB/Redis passwords, tunnel token, deploy URL. terraform output -json app_secrets | jq -r .lab.db_password"
  value       = { for k, m in local.apps : k => m.secrets }
  sensitive   = true
}
