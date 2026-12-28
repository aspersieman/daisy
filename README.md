# Daisy

Daisy is a private daily wellness journal built with PocketBase and Nuxt/Vue. It stores a daily 1–10 self-reported rating, searchable/reportable tags, and optional notes. Tags are stored as a JSON string array and can capture food, medication, exercise, or any other activity. The progress view graphs ratings and shows common tags for a selectable date range; the calendar presents daily summaries.

## Stack

- PocketBase 0.30.4, embedded in a Go backend with versioned collection migrations.
- Nuxt 4 / Vue 3 static frontend, served by the PocketBase binary.
- PocketBase email/password authentication and per-account record rules.
- PWA manifest and service worker. Authenticated journal data is deliberately not cached.

## Local development

Requirements: Go 1.24+, Node 22.12+ and pnpm 10.18.2. Enable pnpm with
Corepack (`corepack enable`), or install that pnpm version separately.

```sh
pnpm install
pnpm dev
```

This starts PocketBase at `http://127.0.0.1:8090` and Nuxt at
`http://localhost:3000`; stop both with Ctrl+C. PocketBase applies migrations
on startup. Create an account in its admin UI at `http://127.0.0.1:8090/_/`,
or seed a local demo account:

```sh
pnpm seed
```

Sign in at `http://localhost:3000` with `demo@example.com` / `password1234`.
The demo has approximately two months of sample entries. Seeding again leaves
the demo account unchanged. To delete and recreate the demo account **and all
its entries**, run `pnpm seed:reset`; other accounts are untouched. If the demo
email belongs to a different account, seeding stops without changing it.
These credentials are public and are only for local testing. The seed command
is compiled only into development builds; never use demo credentials in production.

Public account creation is restricted to administrators until explicitly enabled.
Other commands from the repository root:

```sh
pnpm dev:frontend    # Nuxt only
pnpm dev:backend     # PocketBase only
pnpm typecheck       # frontend type check
pnpm test            # backend tests
pnpm build           # generate frontend and build backend/daisy
```

PocketBase writes its database and uploaded files to `backend/pb_data` when run from the backend directory. Back up this directory; it is intentionally excluded from Git. The legacy SQLite database is not imported or modified.

## Deploy to a cloud VM

`deploy.sh` follows Widget's SSH + systemd deployment model. It builds the frontend and Linux backend locally, uploads the binary over SSH, and restarts a systemd service. The server's existing `pb_data` is preserved across deployments.

```sh
./deploy.sh deployment@your-vm
```

The local machine needs Go, Node, and pnpm. The SSH user needs passwordless `sudo`, and the server needs `ssh`, `rsync`, and systemd. The default service user is `daisy`, install directory `/srv/daisy`, architecture `amd64`, and PocketBase listen address `0.0.0.0:8090`. Override `SSH_PORT`, `REMOTE_DIR`, `SERVICE_NAME`, `RUN_USER`, or `GOARCH` as needed. `SKIP_BUILD=1` deploys an already-built `backend/daisy`.

Configure the VM's reverse proxy to terminate HTTPS and forward to port 8090. Restrict direct public access to PocketBase port 8090. On first deployment, visit `/_/` over the secured domain to create the PocketBase superuser, then create user accounts there. Public account registration is disabled by default.

## Data and privacy

The `entries` collection stores the owner relation, ISO calendar day, integer rating, notes, and a JSON array of tags. A unique owner/day index enforces one entry per day. PocketBase list, view, update, and delete rules scope every journal record to its authenticated owner. No health data is sent to third-party services. The service worker does not cache requests or responses.

This journal is for personal tracking and is not a medical device or a substitute for professional medical advice.
