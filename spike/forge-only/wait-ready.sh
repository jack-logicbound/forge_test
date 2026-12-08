#!/bin/bash
# Wait until Forge has provisioned a server. Fails fast, printing the relevant lines of Forge's
# provisioning log, if provisioning breaks (e.g. PHP packages can't be installed).
#   FORGE_API_TOKEN=... ./wait-ready.sh <organization> <server id>
set -euo pipefail
: "${FORGE_API_TOKEN:?set FORGE_API_TOKEN}"
API="https://forge.laravel.com/api/orgs/$1/servers/$2"
get() { curl -fsS -H "Authorization: Bearer $FORGE_API_TOKEN" -H "Accept: application/json" "$API$1"; }

for i in $(seq 1 120); do # up to 30 minutes
  if [ "$(get "" | jq -r '.data.attributes.is_ready')" = "true" ]; then
    echo "Server $2 ready after about $((i * 15)) seconds"
    exit 0
  fi

  event="$(get /events | jq -r '.data[0].id // empty')"
  if [ -n "$event" ]; then
    log="$(get "/events/$event/output" | jq -r '.data.attributes.output // empty')"
    # Only the definitive failure: Forge's log can show NO_PUBKEY / "is not signed" warnings for
    # packages.sury.org before PHP installs. Stopping on those could abandon a server that recovers.
    if grep -qE 'Unable to locate package php' <<<"$log"; then
      echo "Forge provisioning failed. Relevant lines from its log:" >&2
      grep -E 'NO_PUBKEY|is not signed|Unable to locate package' <<<"$log" | sort -u | head -20 >&2
      exit 1
    fi
  fi

  echo "Waiting for Forge to provision server $2 (check $i)"
  sleep 15
done
echo "Server $2 not ready after 30 minutes" >&2
exit 1
