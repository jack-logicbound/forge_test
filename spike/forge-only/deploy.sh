#!/bin/bash
# Deploy the spike site exactly as app CI would: write its .env through Forge's API, deploy,
# wait for Forge's result. Uses app-ci/forge-deploy.sh with a minimal .env for laravel/laravel.
#   FORGE_API_TOKEN=... ./deploy.sh
set -euo pipefail
cd "$(dirname "$0")"
: "${FORGE_API_TOKEN:?set FORGE_API_TOKEN}"

export FORGE_ORG="${FORGE_ORG:-jack-bfh}"
export FORGE_SERVER_ID="$(terraform output -raw server_id)"
export FORGE_SITE_ID="$(terraform output -raw site_id)"

# Forge installs a new site in the background (clone + composer install). Wait for it.
for i in $(seq 1 60); do
  status="$(curl -fsS -H "Authorization: Bearer $FORGE_API_TOKEN" -H "Accept: application/json" \
    "https://forge.laravel.com/api/orgs/$FORGE_ORG/sites/$FORGE_SITE_ID" | jq -r '.data.attributes.status // empty')"
  [ "$status" = "installed" ] && { echo "Site installed"; break; }
  case "$status" in *fail*) echo "Site installation $status in Forge" >&2; exit 1 ;; esac
  [ "$i" -eq 60 ] && { echo "Site still '$status' after 10 minutes" >&2; exit 1; }
  echo "Waiting for Forge to install the site ($status)"; sleep 10
done

# Stand-ins for the production environment's ENV_* secrets and variables.
# In-memory SQLite: the deploy's migrations need no database file or server.
APP_KEY="base64:$(openssl rand -base64 32)"
export ENV_SECRETS_JSON="$(jq -n --arg k "$APP_KEY" '{ENV_APP_KEY: $k, ENV_SPIKE_SECRET: "p\"a$s w#rd"}')"
export ENV_VARS_JSON='{"ENV_APP_NAME":"astra-spike","ENV_APP_ENV":"production","ENV_APP_DEBUG":"false","ENV_DB_CONNECTION":"sqlite","ENV_DB_DATABASE":":memory:","ENV_SESSION_DRIVER":"file","ENV_CACHE_STORE":"file","ENV_QUEUE_CONNECTION":"sync"}'

bash ../../app-ci/forge-deploy.sh

SITE="$(terraform output -raw site_name)"
# Forge assigns the IP during provisioning, after Terraform saved the server, so ask Forge.
IP="$(curl -fsS -H "Authorization: Bearer $FORGE_API_TOKEN" -H "Accept: application/json" \
  "https://forge.laravel.com/api/orgs/$FORGE_ORG/servers/$FORGE_SERVER_ID" | jq -r '.data.attributes.ip_address')"
echo "Checking http://$IP/up with Host: $SITE"
code="$(curl -sS --retry 5 --retry-delay 5 --retry-all-errors -D up.headers -o up.body -w '%{http_code}' -H "Host: $SITE" "http://$IP/up" || true)"
if [ "$code" != "200" ]; then
  # Show who answered (nginx default site vs Laravel) to diagnose.
  echo "--- /up response headers:"; cat up.headers
  echo "--- /up body (first 600 bytes):"; head -c 600 up.body; echo
  echo "--- / with the same Host: HTTP $(curl -sS -o /dev/null -w '%{http_code}' -H "Host: $SITE" "http://$IP/")"
  echo "--- / without Host: HTTP $(curl -sS -o /dev/null -w '%{http_code}' "http://$IP/")"
fi
echo "HTTP $code"
[ "$code" = "200" ] || { echo "Site health check failed (expected 200)" >&2; exit 1; }
