# One Laravel app = one GitHub repo + one Forge server and site + one private DB droplet
# + its Cloudflare tunnel, DNS and Access rules. Add an app by adding a module block in apps.tf.

# ---------------------------------------------------------------- shared platform settings (from the root module)
variable "platform" {
  description = "Shared settings built once in the root module (local.platform). Not per app."
  type = object({
    manage_forge            = bool
    forge_organization      = string
    forge_do_credential_id  = string
    baseline_recipe_id      = string # null when manage_forge = false
    region                  = string
    vpc_id                  = string
    forge_ssh_cidrs         = list(string)
    admin_ssh_cidrs         = list(string)
    db_ssh_key_fingerprints = list(string)
    cloudflare_account_id   = string
    cloudflare_zone_id      = string
    admin_emails            = list(string)
    github_owner            = string
    ci_files                = map(string) # path in app repo => content, written at creation
    backup_bucket           = string      # "" = no backups
    backup_age_recipient    = string
  })
}

variable "forge_ci_token" {
  description = "Forge API token the app repo CI uses to write the .env and deploy (scopes: server:view, site:manage-environment, site:manage-deploys)."
  type        = string
  sensitive   = true
  default     = ""
}

variable "backup_credentials" {
  description = "Spaces keys the DB droplet uses to upload encrypted backups."
  type = object({
    access_key = string
    secret_key = string
  })
  sensitive = true
  default   = { access_key = "", secret_key = "" }
}

# ---------------------------------------------------------------- the app
variable "name" {
  description = "Short app name, lowercase letters, digits and dashes. Used for the Forge server, droplets, repo and database names."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}$", var.name))
    error_message = "Use 2 to 31 lowercase letters, digits or dashes, starting with a letter."
  }
}

variable "hostname" {
  description = "Public hostname, in the Cloudflare zone."
  type        = string
}

variable "ssh_hostname" {
  description = "Hostname for SSH through Cloudflare Access."
  type        = string
}

variable "protected_paths" {
  description = "App paths that require a Cloudflare Access login."
  type        = list(string)
  default     = ["horizon", "telescope", "pulse"]
}

# ---------------------------------------------------------------- GitHub repo
variable "repo_name" {
  description = "Repo name; defaults to the app name."
  type        = string
  default     = null
}

variable "repo_visibility" {
  description = "private needs GitHub Team (or Pro) for rulesets and environment protection to be enforced."
  type        = string
  default     = "private"
}

variable "template_repository" {
  description = "owner/name of a template repo holding the Laravel skeleton. Forge's first install needs a real app, so set this for new apps."
  type        = string
  default     = ""
}

variable "required_approvals" {
  description = "Approving reviews needed to merge to main. 0 only for a solo lab."
  type        = number
  default     = 1
}

variable "required_checks" {
  description = "CI jobs that must pass before merge (job names in the standard ci.yml)."
  type        = list(string)
  default     = ["tests", "lint", "sast", "sca", "secrets"]
}

# ---------------------------------------------------------------- Forge server and site
variable "branch" {
  type    = string
  default = "main"
}

variable "server_size" {
  description = "Droplet size passed to Forge (ocean2 size_id)."
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "php_version" {
  description = "PHP identifier as Forge expects it, e.g. php84."
  type        = string
  default     = "php84"
}

variable "ubuntu_version" {
  type    = string
  default = "24.04"
}

variable "install_tunnel" {
  description = "Run the one-off Forge recipe that installs this app's Cloudflare Tunnel token."
  type        = bool
  default     = false
}

variable "public_web" {
  description = "true: droplet accepts 80/443 from anywhere (first setup only). false: traffic only through the tunnel."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------- database droplet
variable "db_size" {
  type    = string
  default = "s-1vcpu-1gb"
}

variable "db_image" {
  type    = string
  default = "ubuntu-24-04-x64"
}

# ---------------------------------------------------------------- .env
variable "manage_app_key" {
  description = "true: Terraform generates APP_KEY. Set false for an existing app and add its key as the ENV_APP_KEY secret by hand (changing the key breaks encrypted data and sessions)."
  type        = bool
  default     = true
}
