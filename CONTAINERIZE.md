# CONTAINERIZE - Solo/R-Assist

Archetype: go. Generated 2026-11-20T22:42:20+07:00 by .opencode/scripts/render.sh on branch chore/containerize (uncommitted).

## Generated files
- Dockerfile (template: Dockerfile.go)
- Jenkinsfile (CI only; parameters REGISTRY, HARBOR_PROJECT, HARBOR_CRED_ID)
- .dockerignore

## Local run
```sh
bash .opencode/scripts/build.sh Solo/R-Assist
bash .opencode/scripts/smoke.sh Solo/R-Assist
```
Manual run: podman run --rm --network=host --env-file /home/richie/Documents/Programming/Projects/.smoke.env -e PORT=<free-port> containerize/r-assist:local

## Required env var NAMES (values never stored here)
unknown - inspect app config (do not print secret values)

## DB smoke
boot + healthcheck only (DB not smoke-tested). db_driver: sqlite. Never migrate/seed/modify; DBs are live.

## Flags
- R-Assist is a WhatsApp bot: no HTTP port, boot-only smoke; session sqlite is ephemeral - volume decision is HUMAN
- agent label 'go' unverified on k3s Jenkins - confirm with user

Smoke results: 2026-11-21T02:08:25+07:00 boot=PASS http=n/a (no HTTP server) db=not verified (no read-only CLI for go; health endpoint only)
Smoke results: 2026-11-21T15:02:16+07:00 boot=PASS http=n/a (no HTTP server) db=skipped (legacy mysqli app; pgsql not supported without a code rewrite)
Smoke results: 2026-11-21T21:40:22+07:00 boot=PASS http=n/a (no HTTP server) db=skipped (legacy mysqli app; pgsql not supported without a code rewrite)
