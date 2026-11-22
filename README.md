# R-Assist

R-Assist is a personal WhatsApp assistant that lives in a chat window instead of a
web page. You send it messages beginning with `!` and it greets you, lists what it
can do, and takes reminders in plain Indonesian such as `besok jam 18:00` or
`20 menit lagi`. It is built for one person managing their own day through
WhatsApp, with no dashboard or account to maintain.

The bot runs continuously: it pairs with your WhatsApp account once by scanning a
QR code in the terminal, then stays connected and answers messages. Everything it
remembers — the paired session, message logs, and reminders — lives in a single
local `store.db` file.

## What you can do

- Answer any `!`-prefixed message by dispatching it to a command, and reply with
  `Perintah tidak dikenal` plus the help list when the command is unknown.
- Greet you with `!halo` ("Hi <args>! this is Richie's bot answering"), logging
  the exchange.
- List the built-in commands when you send `!help` or `!tolong`.
- Understand Indonesian reminder times — `20 menit lagi`, `jam 10:00`, `besok`,
  and `besok jam 18:00` — resolved in `Asia/Jakarta`.
- Take `!ingatkan` / `!ingatin` to confirm and store a reminder and, on a
  one-second tick, fire due reminders back into the chat — though the scheduler
  is currently stopped immediately (see Limitations).

## How it works

R-Assist is a single Go binary with no HTTP server, no routes, and no web views —
the WhatsApp chat is the interface. On first launch it renders a half-block QR
code to stdout through whatsmeow, then reuses the saved device session on later
runs. Inbound text is matched against the `!` command prefixes; reminder times
become `scheduled_at` values stored in SQLite next to a `logs` table. Both the
message log and the reminder queue share the same `store.db` that whatsmeow uses
to remember the paired device. The architecturally interesting part is the
in-process one-second ticker meant to deliver due reminders — except, as noted
below, it does not get the chance to run.

## Running it

The binary needs CGO because of sqlite3, so a C compiler must be available:

```sh
go mod download
CGO_ENABLED=1 go build -trimpath -o /out/app ./cmd
```

On first run the process prints `WhatsApp bot is running...`, shows a QR code in
the terminal to pair the device, then blocks until `SIGINT` or `SIGTERM`. It reads
no environment variables and needs no `.env` file to start. The container runs
the same binary as its only foreground process, with no web server in front of it.

## Limitations

The reminder scheduler is stopped the moment it starts: `NewConnection` calls
`Start()` and then defers `Stop()` before returning (`internal/bot/connection.go:65`,
`internal/bot/connection.go:67`), so the ticker goroutine exits and reminders
never fire. This is a high-severity defect and the single most consequential bug
in the app.

`store.db` is written relative to the working directory with no volume in the
image. If it is lost, the pairing goes with it and the bot reappears unpaired on
the next boot; providing a persistent volume is still an undecided human call.
Running more than one replica also splits the session and data, and two paired
clients on one WhatsApp account can conflict.

Pairing is terminal-only — there is no web login page. A `Client outdated (405)`
message from whatsmeow was observed at runtime, but whether it currently blocks
pairing is UNKNOWN — requires human input.

Developer notes, exact dependency versions, the SQLite tables, and the full risk
list are in [TECHNICAL.md](TECHNICAL.md).
