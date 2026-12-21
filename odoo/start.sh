#!/bin/bash
# Writes the runtime config from env, then runs nginx and Odoo side by side.
# If either one stops, the container exits and Kubernetes restarts it.
#
#   DATABASE_URL       postgresql://user:pass@host:5432/dbname (Kubeship sets it when a database is attached)
#   ODOO_ADMIN_PASSWD  master password for the database manager
#   ODOO_UPGRADE       optional: comma-separated modules to upgrade before starting (after a restore
#                      or an image update). Name only the changed ones: Kubeship allows 120 s to
#                      become healthy, and "all" took 85 s on 1 CPU. Remove it once healthy.
set -euo pipefail

: "${DATABASE_URL:?DATABASE_URL is not set: attach the Postgres database to this service}"
: "${ODOO_ADMIN_PASSWD:?ODOO_ADMIN_PASSWD is not set: add it as a secret variable}"

CONF=/tmp/odoo.conf
umask 077
python3 - "$CONF" <<'PY'
import configparser, glob, os, sys
from urllib.parse import urlsplit, parse_qs, unquote

u = urlsplit(os.environ["DATABASE_URL"])
db = unquote(u.path.lstrip("/"))
if not (u.hostname and u.username and db):
    sys.exit("DATABASE_URL must include user, host and database name")

c = configparser.ConfigParser(interpolation=None)
c.read("/etc/odoo/odoo.conf")
o = c["options"]
o.update({
    "db_host": u.hostname,
    "db_port": str(u.port or 5432),
    "db_user": unquote(u.username),
    "db_password": unquote(u.password or ""),
    "db_name": db,
    "dbfilter": f"^{db}$",
    "admin_passwd": os.environ["ODOO_ADMIN_PASSWD"],
})
if glob.glob("/mnt/extra-addons/*/__manifest__.py"):  # only when a custom module exists
    o["addons_path"] = "/mnt/extra-addons"
sslmode = parse_qs(u.query).get("sslmode")
if sslmode:
    o["db_sslmode"] = sslmode[0]
with open(sys.argv[1], "w") as f:
    c.write(f)
PY

if [ -n "${ODOO_UPGRADE:-}" ]; then
  echo "Upgrading modules: $ODOO_UPGRADE"
  odoo -c "$CONF" -u "$ODOO_UPGRADE" --stop-after-init --no-http
fi

nginx -e stderr -g 'daemon off;' &
NGINX=$!
odoo -c "$CONF" "$@" &
ODOO=$!

# One signal each, so both stop gracefully: Odoo finishes running requests
# (a second TERM would make it a forced shutdown), nginx QUIT drains connections.
stop() { kill -TERM "$ODOO" 2>/dev/null; kill -QUIT "$NGINX" 2>/dev/null; wait; exit "${1:-143}"; }
trap 'stop 143' TERM INT
set +e
wait -n "$NGINX" "$ODOO"
stop $?
