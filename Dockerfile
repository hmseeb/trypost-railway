# TryPost for Railway: upstream's production image plus three fixes.
#   - patch-echo.sh: realtime (Reverb) dials the page's own host, not localhost:8080
#   - boot.sh: generates and persists the Passport key pair upstream requires
#   - create-admin.php: seeds the deployer's account (self-hosted signup is closed)
# Everything else (nginx, php-fpm, Reverb, Horizon, scheduler, migrations) is upstream.
ARG TRYPOST_VERSION=2.1.0
FROM ghcr.io/trypostit/trypost:${TRYPOST_VERSION}

ARG TRYPOST_VERSION
LABEL org.opencontainers.image.source="https://github.com/hmseeb/trypost-railway" \
      org.opencontainers.image.description="TryPost ${TRYPOST_VERSION} packaged for Railway" \
      org.opencontainers.image.licenses="AGPL-3.0"

COPY railway/patch-echo.sh /tmp/patch-echo.sh
RUN sh /tmp/patch-echo.sh && rm /tmp/patch-echo.sh

COPY railway/boot.sh /usr/local/bin/railway-boot.sh
COPY railway/create-admin.php /usr/local/share/railway/create-admin.php
RUN chmod 755 /usr/local/bin/railway-boot.sh

ENV PORT=80
ENTRYPOINT ["/usr/local/bin/railway-boot.sh"]
