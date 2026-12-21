# syntax=docker/dockerfile:1
# Odoo 19 + nginx in one image, for Kubeship (one service, one port: 8080).
# nginx sends /websocket to Odoo's gevent port (8072) and everything else to 8069,
# which is what lets Odoo run with workers (several processes) behind one port.

ARG ODOO_IMAGE=odoo:19.0-20261215

# Stage 1: fetch nginx.org's signing key, so the final image carries no curl or gpg.
FROM debian:trixie-slim AS nginx-key
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl gnupg \
 && curl -fsSL https://nginx.org/keys/nginx_signing.key | gpg --dearmor -o /nginx.gpg

# Stage 2: the runtime image.
FROM ${ODOO_IMAGE}
USER root
COPY --from=nginx-key /nginx.gpg /usr/share/keyrings/nginx.gpg
# nginx from nginx.org (current stable, patched), plus the latest OS security updates.
RUN . /etc/os-release \
 && echo "deb [signed-by=/usr/share/keyrings/nginx.gpg] https://nginx.org/packages/ubuntu ${VERSION_CODENAME} nginx" \
      > /etc/apt/sources.list.d/nginx.list \
 && apt-get update \
 && apt-get upgrade -y \
 && apt-get install -y --no-install-recommends nginx \
 && rm -rf /var/lib/apt/lists/* /etc/nginx/conf.d/*

COPY nginx/nginx.conf /etc/nginx/nginx.conf
COPY --chown=odoo:odoo odoo/odoo.conf /etc/odoo/odoo.conf
COPY --chmod=0755 odoo/start.sh /usr/local/bin/start.sh
COPY --chown=odoo:odoo addons/ /mnt/extra-addons/

USER odoo
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/start.sh"]
