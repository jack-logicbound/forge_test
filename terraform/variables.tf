# Platform-wide settings only. Per-app settings live in the module blocks in apps.tf.

# ---------------------------------------------------------------- credentials (environment only, never in files)
variable "do_token" {
  description = "DigitalOcean API token (droplet, firewall, vpc read/write)."
  type        = string
  sensitive   = true
}

variable "cloudflare_api_token" {
  description = "Cloudflare token: Zone DNS Edit, Account Cloudflare Tunnel Edit, Access Apps and Policies Edit."
  type        = string
  sensitive   = true
}

variable "forge_api_token" {
  description = "Forge organisation API token."
  type        = string
  sensitive   = true
  default     = ""
}

variable "forge_ci_token" {
  description = "Forge token for app repo CI (.env sync and deploys). Scopes: server:view, site:manage-environment, site:manage-deploys. Ideally a dedicated Forge service user."
  type        = string
  sensitive   = true
  default     = ""
}

variable "spaces_access_key" {
  description = "Spaces key the DB droplets use to upload backups (scope it to the backup bucket)."
  type        = string
  sensitive   = true
  default     = ""
}

variable "spaces_secret_key" {
  type      = string
  sensitive = true
  default   = ""
}

# ---------------------------------------------------------------- GitHub
variable "github_owner" {
  description = "User or organisation that owns the app repos."
  type        = string
}

# ---------------------------------------------------------------- Forge
variable "manage_forge" {
  description = "true: Terraform drives Forge (recipe, servers, sites). false: create servers and sites in Forge by hand, named after each app."
  type        = bool
  default     = true
}

variable "forge_organization" {
  description = "Forge organisation slug (from the Forge URL)."
  type        = string
  default     = ""
}

variable "forge_do_credential_id" {
  description = "ID of the DigitalOcean credential connected in Forge."
  type        = string
  default     = ""
}

variable "forge_ssh_cidrs" {
  description = "Forge's published IP addresses as /32s. Only these may SSH to app droplets."
  type        = list(string)
}

# ---------------------------------------------------------------- DigitalOcean
variable "platform_name" {
  description = "Prefix for shared resources (VPC, recipes)."
  type        = string
  default     = "astra-lab"
}

variable "region" {
  type    = string
  default = "syd1"
}

variable "admin_ssh_cidrs" {
  description = "Admin IPs allowed to SSH directly during setup. Set to [] once Access SSH works."
  type        = list(string)
  default     = []
}

variable "db_ssh_key_fingerprints" {
  description = "SSH keys (already in your DigitalOcean account) for root on DB droplets."
  type        = list(string)
}

# ---------------------------------------------------------------- Cloudflare
variable "cloudflare_account_id" {
  type = string
}

variable "cloudflare_zone_id" {
  type = string
}

variable "zone_name" {
  description = "The Cloudflare zone's domain, e.g. example-lab.com. App hostnames are built from it."
  type        = string
}

variable "admin_emails" {
  description = "Emails allowed through Cloudflare Access (SSH and admin dashboards)."
  type        = list(string)
}

# ---------------------------------------------------------------- backups (optional)
variable "backup_bucket" {
  description = "Spaces bucket for encrypted DB backups (one folder per app). Empty = no backups."
  type        = string
  default     = ""
}

variable "backup_age_recipient" {
  description = "Public key from age-keygen (age1...). The private key never goes on a server."
  type        = string
  default     = ""
}

# ---------------------------------------------------------------- lab
variable "lab_template_repository" {
  description = "owner/name of your sample Laravel app, marked as a template repo. New app repos are created from it."
  type        = string
  default     = ""
}
