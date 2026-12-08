# Remote state for the spike (Spaces, S3-compatible). The bucket comes from -backend-config.
key    = "spike/forge-only/terraform.tfstate"
region = "us-east-1" # required by the S3 backend; Spaces ignores it

endpoints = {
  s3 = "https://syd1.digitaloceanspaces.com"
}

skip_credentials_validation = true
skip_requesting_account_id  = true
skip_metadata_api_check     = true
skip_region_validation      = true
skip_s3_checksum            = true

# Locking via a lock file next to the state; whether Spaces supports it is tested by the run.
use_lockfile = true
