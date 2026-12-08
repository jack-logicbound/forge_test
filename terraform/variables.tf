# ---------------------------------------------------------------- credentials
variable "do_token" {
  description = "DigitalOcean API token for Terraform (scoped: droplet, firewall, vpc read/write)."
  type        = string
  sensitive   = true
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token with Zone:DNS:Edit, Account:Cloudflare Tunnel:Edit, Account:Access: Apps and Policies:Edit."
  type        = string
  sensitive   = true
}

variable "cloudflare_account_id" {
  description = "Cloudflare account ID (dashboard sidebar)."
  type        = string
}

variable "cloudflare_zone_id" {
  description = "Zone ID of the spare lab domain on Cloudflare."
  type        = string
}

variable "forge_api_token" {
  description = "Forge organisation API token (Forge > organisation settings > API)."
  type        = string
  sensitive   = true
  default     = ""
}

# ---------------------------------------------------------------- Forge: server and site
variable "manage_forge" {
  description = "true: Terraform drives Forge (recipe, server, site) through the laravelforge provider. false: create the server and site in Forge by hand; Terraform only looks the droplet up by forge_server_name."
  type        = bool
  default     = true
}

variable "forge_organization" {
  description = "Forge organisation slug (from the Forge URL)."
  type        = string
  default     = ""
}

variable "forge_do_credential_id" {
  description = "ID of the DigitalOcean credential connected in Forge (Forge creates the droplet with it)."
  type        = string
  default     = ""
}

variable "forge_server_name" {
  description = "Name of the Forge app server. Also the droplet name Terraform uses to find it in DigitalOcean."
  type        = string
}

variable "region" {
  description = "DigitalOcean region slug for the VPC, the Forge server and the DB droplet."
  type        = string
  default     = "syd1"
}

variable "forge_server_size" {
  description = "Droplet size passed to Forge (ocean2 size_id). If Forge rejects it, use the size ID Forge's API expects."
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "forge_ubuntu_version" {
  type    = string
  default = "24.04"
}

variable "forge_php_version" {
  description = "PHP version identifier as Forge expects it, e.g. php84."
  type        = string
  default     = "php84"
}

variable "forge_isolated_user" {
  description = "System user for the isolated site."
  type        = string
  default     = "astraapp"
}

variable "app_repository" {
  description = "GitHub repository for the sample app, owner/name."
  type        = string
  default     = ""
}

variable "app_branch" {
  type    = string
  default = "main"
}

variable "install_tunnel" {
  description = "Step 4: run the one-off Forge recipe that installs the Cloudflare Tunnel token on the server."
  type        = bool
  default     = false
}

variable "forge_ssh_cidrs" {
  description = "Forge's published IP addresses as /32 CIDRs (copy from the Forge docs). Only these may SSH to the app droplet."
  type        = list(string)
}

variable "admin_ssh_cidrs" {
  description = "Your own IP(s) as /32, allowed to SSH during setup. Set to [] once Cloudflare Access SSH works."
  type        = list(string)
  default     = []
}

variable "public_web" {
  description = "true: app droplet accepts 80/443 from anywhere (initial setup). false: no inbound web at all; traffic only via Cloudflare Tunnel (step 4)."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------- the database droplet (Terraform-managed, not Forge)
variable "db_size" {
  description = "Droplet size slug for the database server."
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "db_image" {
  type    = string
  default = "ubuntu-24-04-x64"
}

variable "db_ssh_key_fingerprints" {
  description = "Fingerprints of SSH keys already added to your DigitalOcean account, for root access to the DB droplet."
  type        = list(string)
}

variable "db_name" {
  type    = string
  default = "app"
}

variable "db_user" {
  type    = string
  default = "app"
}

# ---------------------------------------------------------------- backups (step 5, optional)
variable "backup_bucket" {
  description = "Spaces bucket name for encrypted DB backups. Leave empty to skip backups."
  type        = string
  default     = ""
}

variable "spaces_access_key" {
  type      = string
  default   = ""
  sensitive = true
}

variable "spaces_secret_key" {
  type      = string
  default   = ""
  sensitive = true
}

variable "backup_age_recipient" {
  description = "Public key from `age-keygen` (age1...). Backups are encrypted to it; keep the private key off the server."
  type        = string
  default     = ""
}

# ---------------------------------------------------------------- Cloudflare edge (step 4)
variable "app_hostname" {
  description = "Public hostname for the app, e.g. app.example.com (must be in the lab zone)."
  type        = string
}

variable "ssh_hostname" {
  description = "Hostname for SSH through Cloudflare Access, e.g. ssh.example.com."
  type        = string
}

variable "admin_emails" {
  description = "Emails allowed through Cloudflare Access (SSH and admin dashboards)."
  type        = list(string)
}

variable "protected_paths" {
  description = "App paths that require Cloudflare Access login."
  type        = list(string)
  default     = ["horizon", "telescope", "pulse"]
}
