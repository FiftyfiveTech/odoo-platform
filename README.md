# odoo-platform

Odoo 19 Community for Kubeship: one image (Odoo + nginx), one port, deployed from this repo.

```
Kubeship gateway (TLS) → :8080 nginx ─┬─ /websocket → :8072 Odoo gevent (live chat, notifications)
                                      └─ everything  → :8069 Odoo (2 workers + cron)
                                                        ├─ Postgres: Kubeship managed database
                                                        └─ /var/lib/odoo: Kubeship volume (files, sessions)
```

| File | What it is |
|---|---|
| `Dockerfile` | Multi-stage: stage 1 fetches nginx.org's key, stage 2 is `odoo:19.0-<date>` + nginx (nginx.org stable) + OS updates |
| `nginx/nginx.conf` | Routing, 64 MB uploads, gzip, long timeouts; runs as the non-root `odoo` user |
| `odoo/odoo.conf` | Settings only, no secrets: `proxy_mode`, `list_db = False`, workers, memory limits |
| `odoo/start.sh` | Writes the database and admin password into the config from env, runs nginx + Odoo |
| `addons/` | Custom modules (none yet) |
| `scripts/` | `backup.sh` (on the old VM), `restore.sh` (into Kubeship) |

## Deploy on Kubeship

1. **Database:** create a Postgres database (version 16, same as the VM), database name e.g. `odoo`.
2. **Volume:** create a volume, 10 GiB.
3. **Service:** new service from this GitHub repo (Dockerfile at the root).
   - Port `8080`, health path `/web/health`
   - CPU 1, memory 2 GiB; one replica, **autoscaling off** (the volume attaches to one node)
   - Attach the database (sets `DATABASE_URL`) and mount the volume at `/var/lib/odoo`
   - Secret variable `ODOO_ADMIN_PASSWD`: a long random value (the database manager password)
   - Optional `ODOO_UPGRADE`: modules to upgrade on the next start (see "Changing things")
4. **Data:** restore the old VM's data (below).
5. **Domain:** point your Odoo domain at the service.

Every push to the tracked branch builds and deploys a new image. A deploy stops the old pod
before starting the new one (the volume can only be attached once), so expect a short pause.

## Move the data from the old VM

1. On the VM, stop Odoo (`sudo systemctl stop odoo`), then `sudo bash backup.sh`.
2. Copy the `odoo-backup-*` folder off the VM.
3. **Stop** the Odoo service in Kubeship, then `DATABASE_URL=... bash scripts/restore.sh db <folder>`.
   It refuses while anything else is connected (Odoo started on an empty database collides with the restore),
   and sets `report.url` so PDFs are styled. Needs `pg_restore`/`psql` 16+.
4. Set `ODOO_UPGRADE=project` and **start** the service: the image's Odoo build is newer than the VM's, and
   `project` is the one module whose version changed (19.0.1.3 → 19.0.1.4).
5. `DATABASE_URL=... bash scripts/restore.sh files <folder> <namespace> <odoo-pod>` (needs `kubectl`).
6. Remove `ODOO_UPGRADE`. Log in, check records with attachments and print a PDF, then switch DNS.
   Keep the VM (stopped) until you are sure.

## Changing things

- **Odoo update:** change the date tag in `ODOO_IMAGE` (`Dockerfile`), push. Tags: https://hub.docker.com/_/odoo
  If a module's version changed, set `ODOO_UPGRADE` to those modules for one deploy. Avoid `all`:
  it took 85 s on 1 CPU and Kubeship restarts a pod not healthy within 120 s.
- **More capacity:** raise CPU and memory on the service, then `workers` in `odoo.conf`
  (about 1 worker per 0.5 CPU, keeping `workers × limit_memory_hard` within the memory limit).
- **Custom module:** put it in `addons/`, push, then install it from Apps.
