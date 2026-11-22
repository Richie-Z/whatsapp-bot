# R-Assist — technical notes

Companion to [README.md](README.md). Everything here is traced to the analyst
report; the app is a single-process WhatsApp bot with no web surface.

## Stack

- Language: Go 1.24.6 (toolchain declared in `go.mod:3`); no application framework,
  just the whatsmeow client library.
- WhatsApp client: `go.mau.fi/whatsmeow v0.0.0-20250816112049-1b82e4b52df1`
  (`go.mod:8`, `go.sum:40-41`).
- Storage: `github.com/mattn/go-sqlite3 v1.14.32` (`go.mod:6`, `go.sum:22-23`),
  CGO-backed.
- Terminal QR: `github.com/mdp/qrterminal v1.0.1` (`go.mod:7`); WebSocket transport
  `github.com/gorilla/websocket v1.5.3` (`go.mod:15`);
  `google.golang.org/protobuf v1.36.7` (`go.mod:9`).

Go has no separate manifest/lock split here: `go.mod` pins direct versions and
`go.sum` records the same exact versions and hashes (whatsmeow matches at
`go.mod:8` and `go.sum:40`), so there is no manifest-vs-lock disagreement to
reconcile. The inventory `runtime: alpine:3.20` matches `Dockerfile:9`.

## Architecture

Entry point is `func main` at `cmd/main.go:12-24`. It opens a WhatsApp connection
via `NewConnection`, registers a message handler, prints `WhatsApp bot is
running...` (`cmd/main.go:18`), blocks on `SIGINT`/`SIGTERM`, and disconnects on
exit (`cmd/main.go:13-23`).

There is no HTTP server, no listening port, no front controller, and no rendering
layer. A source-wide grep for `http.`/`ListenAndServe`/`HandleFunc`/`net/http`
returned zero matches; `cmd/main.go` imports only `fmt`, `os`, `os/signal`,
`syscall`, and the bot package (`cmd/main.go:3-10`). The toolchain smoke passes
`-e PORT=<free-port>` (`CONTAINERIZE.md:15`) but the app never calls `os.Getenv`,
so `PORT` is ignored; smoke is boot-only with HTTP `n/a` (`CONTAINERIZE.md:24,27-29`).

Dispatch is an in-memory switch over inbound `*events.Message`: `Handler.Route` →
`handleTextMessage` accepts an event with a non-empty conversation and routes
`!`-prefixed text (`internal/bot/handler.go:23-57`). The three command handlers
are `halo.Run` (`internal/commands/halo/halo.go:11-18`), `help.Run`
(`internal/commands/help/help.go:11-18`), and `ingatkan.Run`
(`internal/commands/ingatkan/ingatkan.go:21-44`). Unknown commands get `Perintah
tidak dikenal` plus help (`internal/bot/handler.go:47-57`).

Background work is a single in-process `time.Ticker` goroutine
(`internal/service/scheduler.go:25-37`); there is no external queue or worker. See
Operational risks — the ticker is stopped almost immediately.

## Data model

All state is one SQLite file, `store.db`, opened relative to the process working
directory (`/home/appuser` in the image, `Dockerfile:11`) twice: through whatsmeow's
`sqlstore` (`internal/bot/connection.go:23`, DSN `file:store.db?_foreign_keys=on`)
and through raw `database/sql` (`internal/storage/db.go:12-17`). There is no
migrations directory and no SQL dump.

- `logs` — created by a hand-written `CREATE TABLE IF NOT EXISTS` at
  `internal/storage/db.go:19-26`. Columns: `id` INTEGER PK AUTOINCREMENT, `sender`
  TEXT, `message` TEXT, `reply` TEXT, `created_at` TIMESTAMP DEFAULT
  CURRENT_TIMESTAMP. Written by `LogMessage` (`internal/service/logger.go:7-12`);
  no declared relationships.
- `reminders` — created by inline DDL at `internal/storage/db.go:28-36` with an
  index at `:37`. Columns: `id` INTEGER PK AUTOINCREMENT, `chat_jid` TEXT NOT NULL,
  `message` TEXT NOT NULL, `scheduled_at` DATETIME NOT NULL, `status` TEXT NOT NULL
  DEFAULT 'pending', `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP, `sent_at`
  TIMESTAMP. `chat_jid` is a WhatsApp JID parsed at send time
  (`internal/service/scheduler.go:77`); index `idx_reminders_due(status,
  scheduled_at)`.
- whatsmeow device/session tables — owned by `whatsmeow/store/sqlstore`, not this
  repo (`internal/bot/connection.go:23,28`). `GetFirstDevice` supplies the
  `deviceStore` used to build the client (`internal/bot/connection.go:28-39`).
  Their schema is UNKNOWN — requires human input (it lives inside the pinned
  library, not in source).

Gap worth naming: `logs` and `reminders` are queried with no migration and no dump
— both exist only because boot runs `CREATE TABLE IF NOT EXISTS` / `CREATE INDEX`
via `DB.Exec` (`internal/storage/db.go:39`). Nothing is reconstructed beyond the
verbatim DDL in that file.

## Auth

No application-level auth. The only "login" is WhatsApp device pairing through
whatsmeow: on first run (`client.Store.ID == nil`) a half-block QR is rendered to
stdout with `qrterminal.GenerateHalfBlock` (`internal/bot/connection.go:41-53`),
and later runs reuse the stored device session (`internal/bot/connection.go:54-59`).
There is no HTTP router, middleware, guard, registration, or password reset —
nothing to gate, because there is no server. Pairing is terminal-only; there is no
web login page.

## External services

- WhatsApp, over `go.mau.fi/whatsmeow` on `gorilla/websocket`
  (`go.mod:8,15`, `internal/bot/connection.go:12,39`). No payment, maps, SMS, or
  OAuth integrations.
- SQLite via `go-sqlite3` (CGO), local file `store.db`
  (`internal/bot/connection.go:16,23`, `internal/storage/db.go:7,14`). No external
  database server, cache, queue, mail, or object storage. Session state is
  whatsmeow device/session data in the same SQLite file
  (`internal/bot/connection.go:23,28`).
- Env var names: none. There are no `.env*` files and no `os.Getenv` call in
  source; `CONTAINERIZE.md:17-18` records env names as "unknown". `PORT` appears
  only in the toolkit manual-run command (`CONTAINERIZE.md:15`) and the app does
  not read it. No values recorded.

## Operational risks

- **high** — The reminder scheduler is stopped immediately after it starts.
  `NewConnection` calls `sched.Start()`, registers `defer sched.Stop()` at
  `internal/bot/connection.go:65`, then returns the client at
  `internal/bot/connection.go:67`. The deferred `Stop()` closes the stop channel
  as the function returns, so the ticker goroutine exits right away and reminders
  never fire (`internal/service/scheduler.go:25-40`). This is the single most
  consequential defect.
- **high** — `store.db` is ephemeral, relative-path state holding both the
  whatsmeow pairing identity and the bot's `logs`/`reminders`
  (`internal/bot/connection.go:23`, `internal/storage/db.go:14`). The image defines
  no volume (`Dockerfile:1-14`); losing the file re-reads as unpaired on restart
  and loses all reminders. `CONTAINERIZE.md:24` defers the volume decision to a
  human.
- **medium** — Every DB error on open/exec panics and kills the process, with no
  retry/backoff (`internal/bot/connection.go:24-26,29-31,34-36,44-46,56-58`).
- **medium** — Reported runtime behaviour (orchestrator handoff, not present in
  source): whatsmeow logs `Client outdated (405)`, which can break the
  handshake/pairing. Whether it currently blocks pairing is UNKNOWN — requires
  human input (verify from runtime logs / the version at `go.mod:8`).
- **medium** — Boot-time side effects: opening the sqlite store, calling
  `GetFirstDevice`, and running `CREATE TABLE IF NOT EXISTS` / `CREATE INDEX`
  (`internal/bot/connection.go:23-33`, `internal/storage/db.go:39`) mean boot
  depends on the working dir being writable. There is no DB query during `go
  build` itself.
- **medium** — The `go` Jenkins agent label is unverified on the k3s builders
  (`CONTAINERIZE.md:25`); `Jenkinsfile:19` uses `agent { label 'go' }` for verify
  and `Jenkinsfile:38` uses `label 'buildah'` for the image build.
- **low** — Inventory `queue_scheduler:false` conflicts with the in-process ticker
  started in source (`internal/service/scheduler.go:25-37`); there is no external
  worker to fail to start, only the immediate-stop bug above.
- **low** — The process working directory must be writable so `store.db` can be
  created (`internal/bot/connection.go:23`, `Dockerfile:11-13`).

Breaks above one replica: yes. Each pod would hold its own `store.db`; only the pod
that completed QR pairing has a valid WhatsApp session, reminders/logs split
across pods, and two paired clients on one account can conflict. Needs shared
storage and a single owner of the pairing session (`internal/bot/connection.go:23`,
`CONTAINERIZE.md:24`).

No hardcoded credentials were found in source; the only secret-like artifact is
the WhatsApp session in `store.db` at runtime, which is not committed.

## Container layout

Single foreground Go binary, no web server, FPM, nginx, FrankenPHP, or process
manager. Two-stage build: `golang:1.24-alpine` installs `gcc musl-dev`, runs `go
mod download`, then `CGO_ENABLED=1 go build -trimpath -o /out/app ./cmd`
(`Dockerfile:1-7`); the `alpine:3.20` runtime stage installs `ca-certificates`,
creates `appuser`, copies the binary to `/app`, drops to `USER appuser`, and sets
`ENTRYPOINT ["/app"]` (`Dockerfile:9-14`).

Load-bearing constraints: CGO is required by sqlite3 (`Dockerfile:3,7`), and the
non-root app user needs a writable working directory for `store.db`
(`Dockerfile:11-13`). No repo-local Dockerfile fixes are documented beyond the
standard Go template — `CONTAINERIZE.md:5-8` lists only the generated `Dockerfile`
(template `Dockerfile.go`), `Jenkinsfile`, and `.dockerignore`.

Not one of the six never-re-render repos: `R-Assist` is reproducible from the Go
template (`CONTAINERIZE.md:3`, template `Dockerfile.go`), so re-rendering does not
destroy a local fix.
