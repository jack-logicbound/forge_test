#!/bin/bash
# Build madewithlove/laravelforge v1.1.0 with the servers fix, until it's released upstream.
#   1. Unset Optional+Computed nested blocks (akamai, aws, ...) failed at plan with
#      "<field> is missing from object": the replace-on-change plan modifier on nested blocks
#      round-trips through generated types that can't hold an unknown object. Replacement is
#      now decided in ModifyPlan from raw values (servers, domain certificates); no generated
#      code is changed, so `make generate` keeps the fix.
#   2. After create, unconfigured inputs stayed unknown in state, so Terraform rejected the
#      result and the new server was left untracked (and billed).
#   3. Create sent the cloud provider as "cloud_provider"; Forge's API requires "provider" (HTTP 422).
#   4. Region VPCs: Forge returns subnets as an array; decoding failed after the VPC was created.
#   5. Sites and queue workers had the same unknown-after-create problem as servers (a shared
#      NullUnknowns helper now resolves them), and allow_wildcard_subdomains is sent as a JSON
#      boolean (Forge rejects the string "false").
#   6. Queue workers: Forge's response has no name (or startsecs/stopsignal/stopwaitsecs), and the
#      provider blanked the configured name after create ("inconsistent result after apply").
#   7. Drift: site refresh kept configured values for push_to_deploy, php_version and branch, so
#      changes made in Forge's UI never showed in a plan. Refresh now reads them from Forge.
# Output: ./bin/terraform-provider-laravelforge and ./bin/dev.tfrc. Use it with:
#   export TF_CLI_CONFIG_FILE="$PWD/provider-patch/bin/dev.tfrc"
# (with dev_overrides, skip `terraform init` for this provider; Terraform warns that it's in use)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
git clone -q --depth 1 --branch v1.1.0 https://github.com/madewithlove/terraform-provider-laravelforge.git "$WORK/src"
cd "$WORK/src"
git apply "$HERE/laravelforge-v1.1.0-servers.patch"
go test ./... >/dev/null
mkdir -p "$HERE/bin"
go build -o "$HERE/bin/terraform-provider-laravelforge" .
cat > "$HERE/bin/dev.tfrc" <<TFRC
provider_installation {
  dev_overrides {
    "madewithlove/laravelforge" = "$HERE/bin"
  }
  direct {}
}
TFRC
echo "Built $HERE/bin/terraform-provider-laravelforge (tests pass)"
