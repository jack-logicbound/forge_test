#!/bin/bash
# Prove a backup restores: fetch the newest encrypted dump from Spaces, decrypt it with the
# age PRIVATE key (kept on your machine, never on the server), load it into a throwaway
# MySQL container and print table row counts.
#
# Needs: rclone (with a "spaces" remote configured), age, docker.
#   BUCKET=astra-lab-backups AGE_KEY=~/lab-backup.key ./scripts/restore-test.sh
set -euo pipefail
: "${BUCKET:?set BUCKET to the Spaces bucket name}"
: "${AGE_KEY:?set AGE_KEY to the age identity (private key) file}"
REMOTE="${RCLONE_REMOTE:-spaces}"
DB="${DB_NAME:-app}"
WORK="$(mktemp -d)"
CONTAINER="restore-test-$$"
trap 'docker rm -f "$CONTAINER" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

LATEST="$(rclone lsf "$REMOTE:$BUCKET/db" | sort | tail -1)"
[ -n "$LATEST" ] || { echo "no backups found in $REMOTE:$BUCKET/db" >&2; exit 1; }
echo "Restoring $LATEST"

rclone cat "$REMOTE:$BUCKET/db/$LATEST" | age -d -i "$AGE_KEY" | gunzip > "$WORK/restore.sql"

docker run -d --name "$CONTAINER" -e MYSQL_ROOT_PASSWORD=restore mysql:8.0 >/dev/null
echo -n "Waiting for MySQL"
until docker exec "$CONTAINER" mysqladmin -uroot -prestore ping --silent >/dev/null 2>&1; do
  echo -n "."; sleep 2
done
echo

docker exec -i "$CONTAINER" mysql -uroot -prestore < "$WORK/restore.sql"
docker exec "$CONTAINER" mysql -uroot -prestore -e \
  "SELECT table_name, table_rows FROM information_schema.tables WHERE table_schema='$DB' ORDER BY table_name;"
echo "Restore OK from $LATEST"
