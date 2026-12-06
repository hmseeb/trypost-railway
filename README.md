# TryPost on Railway

Railway template and wrapper image for [TryPost](https://github.com/trypostit/trypost) 2.1.0, the open-source social media scheduler (AGPL-3.0).

The deployer guide is [TEMPLATE_OVERVIEW.md](TEMPLATE_OVERVIEW.md), which is also the marketplace listing.

## Image

`ghcr.io/hmseeb/trypost-railway:2.1.0` is built from [Dockerfile](Dockerfile): upstream's `ghcr.io/trypostit/trypost:2.1.0` with four changes.

| Change | Why |
| --- | --- |
| `railway/patch-echo.sh` rewrites the compiled Reverb client config | Upstream's release build bakes `ws://localhost:8080`. nginx already proxies `/app/` to Reverb on :80, so the client now uses `location.hostname` and the page's scheme. |
| `railway/boot.sh` generates a Passport RSA pair onto the volume | The entrypoint exits in production without `PASSPORT_PRIVATE_KEY`/`PUBLIC_KEY`, which a template cannot generate. |
| `railway/create-admin.php` seeds the deployer's account | Self-hosted `/register` is 404 without an invite; upstream's only seeder is `admin@trypost.it` / `password`. Runs only while `users` is empty. |
| Flattened to one layer (`FROM scratch` + `COPY --from`) | Railway's runtime did not honor upstream's layer deletions. A Laravel provider manifest listing the dev-only Pail package came back and every boot died with `Class "Laravel\Pail\PailServiceProvider" not found`. Local Docker booted the same image fine. |

The [workflow](.github/workflows/image.yml) runs [test/contract.sh](test/contract.sh) on amd64, then pushes amd64 and arm64.

## Contract test

```bash
docker build -t trypost-railway:test .
IMAGE=trypost-railway:test test/contract.sh
```

It boots the image the way Railway does (image ENTRYPOINT, no start command) with Postgres and Redis and checks: no whiteouts in any layer, the patched bundle, production boot without Passport variables, deployer login, `/register` still 404, keys and user stable across a restart, and a websocket upgrade on `:80/app`.

## Template

| File | Purpose |
| --- | --- |
| `template.json` | Build sheet: services, variables, volume, healthcheck. `$note` keys explain each choice. |
| `upsert.py` | Writes `template.json` to the Railway template (Auromations) and asserts it back. |
| `build_source.py` | Materializes the sheet into a live project for testing. |
| `deploy_as_stranger.py` | Deploys the template into a fresh project, as the deploy button does. |
| `status.py` | Deployment status and logs per service. |

## Bumping TryPost

1. Set `TRYPOST_VERSION` in `Dockerfile` and `.github/workflows/image.yml`, and the image tag in `template.json`.
2. Push. CI fails if `patch-echo.sh` no longer finds the Echo literal.
3. Check `config/horizon.php` for the allowed-emails variable (`HORIZON_ALLOWED_EMAILS` in 2.1.0, `ADMIN_EMAILS` on upstream `main`).
4. `upsert.py` to a draft, `deploy_as_stranger.py`, verify, then upsert the published template.
