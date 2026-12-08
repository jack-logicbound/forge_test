#!/bin/bash
# Deploy to Forge from CI: write the site's .env from GitHub, then deploy and wait for the result.
# Written into each app repo as .github/scripts/forge-deploy.sh by the infrastructure repo.
#
# The .env is built from every secret and variable in the "production" environment whose name
# starts with ENV_ (prefix stripped): ENV_STRIPE_SECRET -> STRIPE_SECRET. Secrets win over
# variables with the same name. The file REPLACES the site's .env in Forge: GitHub is the source
# of truth, and anything set only in Forge's UI is overwritten.
#
# Needs: FORGE_API_TOKEN (scopes: server:view, site:manage-environment, site:manage-deploys),
# FORGE_ORG, FORGE_SERVER_ID, FORGE_SITE_ID, ENV_SECRETS_JSON, ENV_VARS_JSON. Uses curl and jq.
#   --render-only   print the .env with values masked (for checking locally, no Forge calls)
set -euo pipefail

: "${ENV_SECRETS_JSON:?}" "${ENV_VARS_JSON:?}"

render_env() {
  jq -nr --argjson s "$ENV_SECRETS_JSON" --argjson v "$ENV_VARS_JSON" '
    # Plain values unquoted; anything else double-quoted with \ " $ and newlines escaped (phpdotenv v5).
    def q: if test("^[A-Za-z0-9_./:@+,=-]*$") then .
           else "\"" + (gsub("\\\\"; "\\\\") | gsub("\""; "\\\"") | gsub("\\$"; "\\$") | gsub("\n"; "\\n")) + "\""
           end;
    ($v + $s)
    | to_entries
    | map(select(.key | startswith("ENV_")) | {k: .key[4:], v: (.value | tostring)})
    | sort_by(.k)
    | map("\(.k)=\(.v | q)")
    | join("\n")'
}

ENV_CONTENT="$(render_env)"

if [ "${1:-}" = "--render-only" ]; then
  printf '%s\n' "$ENV_CONTENT" | sed -E 's/=.+$/=***/'
  exit 0
fi

: "${FORGE_API_TOKEN:?}" "${FORGE_ORG:?}" "${FORGE_SERVER_ID:?}" "${FORGE_SITE_ID:?}"

# Refuse to wipe a working .env with an empty or broken one.
grep -q '^APP_KEY=' <<<"$ENV_CONTENT" || { echo "::error::No ENV_APP_KEY in the production environment; refusing to replace the site's .env." >&2; exit 1; }

API="https://forge.laravel.com/api/orgs/$FORGE_ORG/servers/$FORGE_SERVER_ID/sites/$FORGE_SITE_ID"
forge() { # method path [json-body-file]
  local args=(-fsS -X "$1" "$API$2" -H "Authorization: Bearer $FORGE_API_TOKEN" -H "Accept: application/json")
  [ -n "${3:-}" ] && args+=(-H "Content-Type: application/json" --data-binary "@$3")
  curl "${args[@]}"
}
sha() { shasum -a 256 | cut -d' ' -f1; }

# ---------------------------------------------------------------- 1. write the .env (async in Forge)
BODY="$(mktemp)"
trap 'rm -f "$BODY"' EXIT
jq -n --arg e "$ENV_CONTENT" '{environment: $e, cache: false, queues: false}' > "$BODY"
forge PUT /environment "$BODY" > /dev/null
echo "Sent .env ($(grep -c . <<<"$ENV_CONTENT") keys) to Forge"

# Wait until Forge has written it, so the deployment picks it up.
# ($(...) strips trailing newlines on both sides, so a final newline added by Forge doesn't matter.)
want="$(printf '%s' "$ENV_CONTENT" | sha)"
for i in $(seq 1 30); do
  current="$(forge GET /environment | jq -r '.data.attributes.content' | tr -d '\r')"
  have="$(printf '%s' "$current" | sha)"
  [ "$have" = "$want" ] && { echo ".env applied"; break; }
  [ "$i" -eq 30 ] && { echo "::error::Forge did not apply the .env within 60s" >&2; exit 1; }
  sleep 2
done

# ---------------------------------------------------------------- 2. deploy and wait for the outcome
DEPLOYMENT="$(forge POST /deployments | jq -r '.data.id')"
echo "Forge deployment $DEPLOYMENT started"
for i in $(seq 1 90); do # up to 15 minutes
  STATUS="$(forge GET "/deployments/$DEPLOYMENT" | jq -r '.data.attributes.status')"
  case "$STATUS" in
    finished) echo "Deployment finished"; exit 0 ;;
    failed|failed-build|cancelled)
      echo "::error::Forge deployment $DEPLOYMENT $STATUS; see its log in Forge" >&2; exit 1 ;;
  esac
  sleep 10
done
echo "::error::Forge deployment $DEPLOYMENT still '$STATUS' after 15 minutes" >&2
exit 1
