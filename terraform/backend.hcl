# Remote state in a private DigitalOcean Spaces bucket (S3-compatible).
#   terraform init -backend-config=backend.hcl
# Bucket names are global: change "astra-lab-tfstate" to your own. Keep the bucket private,
# and give its key access to this bucket only. The state holds DB passwords and tunnel tokens.

bucket = "astra-lab-tfstate"
key    = "infrastructure/terraform.tfstate"
region = "us-east-1" # required by the S3 backend; Spaces ignores it

endpoints = {
  s3 = "https://syd1.digitaloceanspaces.com"
}

skip_credentials_validation = true
skip_requesting_account_id  = true
skip_metadata_api_check     = true
skip_region_validation      = true
skip_s3_checksum            = true

# State locking with a lock file next to the state. Needs conditional writes on the bucket;
# whether Spaces supports them is something the lab checks (README step 0). CI also serialises
# runs with a concurrency group.
use_lockfile = true
