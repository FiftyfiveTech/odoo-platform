#!/bin/bash
# Run ON the old VM (sudo). Writes the database dump and the filestore archive to ./odoo-backup-<date>/.
#   sudo bash backup.sh [db-name]      (default: odoo-db)
set -euo pipefail

DB="${1:-odoo-db}"
FILESTORE=/var/lib/odoo/.local/share/Odoo/filestore/$DB
OUT="odoo-backup-$(date +%Y%m%d-%H%M)"
mkdir -p "$OUT"

sudo -u postgres pg_dump -Fc --no-owner --no-acl "$DB" > "$OUT/db.dump"
tar -C "$FILESTORE" -czf "$OUT/filestore.tar.gz" .
sha256sum "$OUT"/* > "$OUT/SHA256SUMS"

ls -lh "$OUT"
echo "Copy $OUT/ off the VM, then run restore.sh."
