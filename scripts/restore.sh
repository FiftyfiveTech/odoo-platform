#!/bin/bash
# Load a backup.sh folder into Kubeship, in two steps (needs psql/pg_restore 16+ and kubectl):
#
#   1. Stop the Odoo service in Kubeship, then load the database:
#        DATABASE_URL=postgresql://... bash restore.sh db <backup-dir>
#   2. Start the service (ODOO_UPGRADE set, see README), then copy the files into its volume:
#        DATABASE_URL=postgresql://... bash restore.sh files <backup-dir> <namespace> <odoo-pod>
#
# Odoo must not be running during step 1: started on an empty database it creates its own
# tables, which collide with the restore and leave it half done.
set -euo pipefail

STEP="${1:?usage: restore.sh db <dir> | files <dir> <namespace> <pod>}" DIR="${2:?backup folder}"
: "${DATABASE_URL:?set DATABASE_URL to the Kubeship database (reach it through the database tunnel)}"
DB="$(python3 -c 'import os,urllib.parse as u; print(u.unquote(u.urlsplit(os.environ["DATABASE_URL"]).path.lstrip("/")))')"
(cd "$DIR" && sha256sum -c --quiet SHA256SUMS)

case "$STEP" in
db)
  others=$(psql "$DATABASE_URL" -Atc "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid()")
  [ "$others" = 0 ] || { echo "Refusing: $others other connection(s) to '$DB'. Stop the Odoo service first." >&2; exit 1; }
  # Objects end up owned by the connecting (app) user.
  pg_restore --clean --if-exists --no-owner --no-acl --exit-on-error -d "$DATABASE_URL" "$DIR/db.dump"
  # PDFs: wkhtmltopdf fetches the page styles from Odoo inside the container,
  # not through the public address (which a pod may not reach).
  psql "$DATABASE_URL" -qc "INSERT INTO ir_config_parameter (key, value, create_date, write_date)
    VALUES ('report.url', 'http://127.0.0.1:8069', now(), now())
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value"
  echo "Database '$DB' restored. Next: set ODOO_UPGRADE (see README), start the service, run the files step."
  ;;
files)
  NS="${3:?namespace}" POD="${4:?pod}"
  # Odoo keeps files under filestore/<database name>, so the folder takes the new name.
  kubectl -n "$NS" exec -i "$POD" -- sh -c \
    "mkdir -p /var/lib/odoo/filestore/$DB && tar -xzf - -C /var/lib/odoo/filestore/$DB" \
    < "$DIR/filestore.tar.gz"
  echo "Files restored. Check a record with an attachment and print a PDF, then remove ODOO_UPGRADE."
  ;;
*) echo "unknown step '$STEP': use db or files" >&2; exit 2 ;;
esac
