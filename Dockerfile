# TryPost for Railway: upstream's production image plus four fixes.
#   - patch-echo.sh: realtime (Reverb) dials the page's own host, not localhost:8080
#   - boot.sh: generates and persists the Passport key pair upstream requires
#   - create-admin.php: seeds the deployer's account (self-hosted signup is closed)
#   - flattened to one layer: Railway's runtime did not honor upstream's layer
#     deletions (whiteouts), resurrecting a Laravel provider manifest that lists
#     the dev-only Pail package, so every boot died with
#     'Class "Laravel\Pail\PailServiceProvider" not found'.
# Everything else (nginx, php-fpm, Reverb, Horizon, scheduler, migrations) is upstream.
ARG TRYPOST_VERSION=2.1.0
FROM ghcr.io/trypostit/trypost:${TRYPOST_VERSION} AS upstream

COPY railway/patch-echo.sh /tmp/patch-echo.sh
RUN sh /tmp/patch-echo.sh && rm /tmp/patch-echo.sh
COPY railway/boot.sh /usr/local/bin/railway-boot.sh
COPY railway/create-admin.php /usr/local/share/railway/create-admin.php
RUN chmod 755 /usr/local/bin/railway-boot.sh

# One layer, so there is nothing for a runtime to un-delete.
FROM scratch
COPY --from=upstream / /

ARG TRYPOST_VERSION
LABEL org.opencontainers.image.source="https://github.com/hmseeb/trypost-railway" \
      org.opencontainers.image.description="TryPost ${TRYPOST_VERSION} packaged for Railway" \
      org.opencontainers.image.licenses="AGPL-3.0"

# Runtime config of the upstream image (php:8.5-fpm-alpine base + TryPost).
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PHP_INI_DIR=/usr/local/etc/php \
    PHP_VERSION=8.5.12 \
    TRYPOST_TARGET=production \
    PORT=80
WORKDIR /var/www/html
STOPSIGNAL SIGQUIT
EXPOSE 80
ENTRYPOINT ["/usr/local/bin/railway-boot.sh"]
