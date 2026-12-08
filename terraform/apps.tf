# Every app Astra runs. A new project starts here: add a block, open a PR, review the plan,
# merge. CI applies it: the repo (with rulesets, CI and deploy secret), the Forge server and
# site, the private DB droplet and the Cloudflare edge all appear together.
#
# Also add the app to the outputs in outputs.tf.

module "lab" {
  source   = "./modules/app"
  platform = local.platform

  backup_credentials = local.backup_credentials
  forge_ci_token     = var.forge_ci_token

  name                = "astra-lab"
  hostname            = "app.${var.zone_name}"
  ssh_hostname        = "ssh.${var.zone_name}"
  template_repository = var.lab_template_repository

  # Lab only: GitHub Free enforces rulesets on public repos, and you can't approve your own PR.
  repo_visibility    = "public"
  required_approvals = 0

  # Lab steps flip these, each as its own PR (README step 5).
  install_tunnel = false
  public_web     = true
}

# A second app looks like this (needs a paid Forge plan: Hobby allows one server):
#
# module "billing" {
#   source             = "./modules/app"
#   platform           = local.platform
#   backup_credentials = local.backup_credentials
#   forge_ci_token     = var.forge_ci_token
#
#   name                = "billing"
#   hostname            = "billing.${var.zone_name}"
#   ssh_hostname        = "ssh-billing.${var.zone_name}"
#   template_repository = "astra/laravel-template"
#   server_size         = "s-2vcpu-2gb"
#   install_tunnel      = true
#   public_web          = false
# }
