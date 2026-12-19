<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/popup/community-dark.svg">
  <img src="img/popup/community-light.svg" width="100%" alt="Pop-up book scene: The village square. Chat, mail, message boards, pastes and shared files: no internet needed.">
</picture>

# Val Ark - Community & Comms Layer

↑ [Docs](README.md) · [Repo root](../README.md)

Val Ark is not only a knowledge bank — it is a place to *talk*. The community layer
adds offline communication on top of the existing mirror so a single Val Ark box is
both the library (ZIMs via Kiwix, TED talks, models, tools) **and** the town square:
message a friend, ask a question on the boards, drop a file for the person next to you,
or send mail to a neighbor — all over the LAN/mesh with the internet unplugged. Like
everything else in Val Ark these services are mirrored for offline install, run
LAN-bound on the Val Ark host, and live framed inside the same web shell as the rest
of the dashboard.

## Contents

- [The Services](#the-services)
- [Architecture](#architecture)
- [Services](#services)
- [Security Model](#security-model)
- [Supervision & Configuration](#supervision--configuration)

## The Services

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/flow/community-dark.svg">
  <img src="img/flow/community-light.svg" width="100%" alt="Animated diagram: The village square. Chat, mail, boards and file drops run on the box and open inside the web UI.">
</picture>

| ID | Name | What it is | Software (why) | Path | Internal port |
|----|------|-----------|----------------|------|---------------|
| `chat` | IRC Chat | Real-time channels + DMs | ngIRCd + The Lounge (tiny C daemon, sqlite-backed web client) | `/app/chat/` | 9000 |
| `mail` | Mail | Local community email | maddy + alps (single static Go SMTP/IMAP binary) | `/app/mail/` | 1323 |
| `forum` | Message Boards | Async threads, Q&A, announcements | NodeBB on the mirrored Redis (no Mongo) | `/app/forum/` | 4567 |
| `paste` | Files & Pastebin | Snippets, file upload, URL shortener | MicroBin (one static Rust binary) | `/app/paste/` | 8085 |
| `gitea` | Git Forge | Git hosting, issues, PRs, wikis, package registries | Gitea (one static Go binary, SQLite) | `/app/gitea/` | 3300 |
| `croc` | File relay | Send a file from one computer to another with a code phrase | croc's own relay (one static Go binary, from the developer stack) | *(no web page)* | 9009-9013, LAN-facing |
| `headscale` | Mesh VPN control | Lets the mirrored Tailscale clients log in and find each other with no internet | Headscale (one static Go binary, SQLite, from the developer stack) | *(no web page)* | 8444 HTTPS + 3478/udp STUN, LAN-facing |
| `registry` | Container registry | `docker pull <ark>:5000/<image>` on a LAN with no internet | CNCF distribution (one static Go binary, from the developer stack) | *(no web page)* | 5000 HTTPS, LAN-facing |

## Architecture

Every community service follows the same three-stage contract — identical to how Kiwix
already lives inside Val Ark:

1. **Mirrored** for offline install. `scripts/tools/<id>.sh` caches the upstream
   binary (or source, when no portable binary exists) into the tools tree per platform,
   exactly like the 45 existing tool mirrors. Nothing is installed on the server itself.
2. **Run LAN-bound** on the Val Ark host. `scripts/services/<id>.sh start|stop|restart|status`
   builds (first run, for source-only components) and launches the service, binding its
   web UI to `127.0.0.1` **always**, so only the reverse proxy can reach it. Only the
   protocol ports honour `VALARK_BIND` (mail's IMAP/submission default `0.0.0.0` for the
   LAN; plaintext native IRC defaults `127.0.0.1`); a web UI never does (#317).
3. **Framed** in the web shell at `/app/<id>/`. `server.js` reverse-proxies the service
   same-origin, so the fixed Val Ark top-nav stays on screen as a permanent
   "back to Val Ark" header (pipe bytes through, no HTML rewriting; services run under
   their proxy base path so links resolve). The offline library used this pattern too
   until it moved to its own origin (#327, [SERVING.md](SERVING.md#the-library-has-its-own-address)).

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {
  'primaryColor': '#1a2230',
  'primaryBorderColor': '#2a3545',
  'primaryTextColor': '#e8edf4',
  'lineColor': '#4da6ff',
  'secondaryColor': '#131921',
  'tertiaryColor': '#0a0e14'
}}}%%
graph TB
    subgraph Browser["LAN Browser (one origin :3000)"]
        style Browser fill:#1a2230,stroke:#4ade80
        SHELL["Val Ark shell<br/>persistent top-nav<br/>'back to Val Ark'"]
    end

    subgraph WebServer["server.js (zero-dep Node, VALARK_WEB_PORT)"]
        style WebServer fill:#1a2230,stroke:#60a5fa
        PROXY["generic /app/&lt;id&gt;/ reverse proxy<br/>+ /kiwix/ on its own origin (#327)"]
        SUP["service liveness probes<br/>(loop.sh (re)starts each cycle)"]
    end

    subgraph Services["Community Services (LAN-bound, VALARK_BIND)"]
        style Services fill:#1a2230,stroke:#a78bfa
        CHAT["chat<br/>ngIRCd + The Lounge<br/>web 127.0.0.1:9000"]
        MAIL["mail<br/>maddy + alps<br/>web 127.0.0.1:1323"]
        FORUM["forum<br/>NodeBB on Redis<br/>127.0.0.1:4567"]
        PASTE["paste<br/>MicroBin<br/>127.0.0.1:8085"]
        GITEA["gitea<br/>Gitea (SQLite)<br/>127.0.0.1:3300"]
    end

    subgraph Storage["Data Root (any disk)"]
        style Storage fill:#1a2230,stroke:#fbbf24
        STATE["val-ark/state/services/&lt;id&gt;<br/>config + creds + history"]
        TOOLS["val-ark/tools/&lt;platform&gt;/&lt;id&gt;<br/>mirrored binaries/source"]
    end

    SHELL --> PROXY
    PROXY -->|/app/chat/| CHAT
    PROXY -->|/app/mail/| MAIL
    PROXY -->|/app/forum/| FORUM
    PROXY -->|/app/paste/| PASTE
    PROXY -->|/app/gitea/| GITEA
    SUP -.->|start/health| Services
    Services --> STATE
    TOOLS -.->|installed from| Services
```

## Services

### IRC Chat — `/app/chat/` (port 9000)

Classic real-time IRC for the LAN: channels and direct messages over **ngIRCd**, a tiny
portable C daemon, with **The Lounge** as a self-hosted web client that keeps persistent,
searchable, sqlite-backed history. Chosen because ngIRCd is a single small C server (no
database service) and The Lounge is the standard always-on web IRC client; both are
deliberately federation-free, so the whole conversation stays on the LAN.

- **Runtime deps:** a C toolchain (make/gcc) builds ngIRCd; The Lounge (pinned **v4.4.3**,
  needs Node ≥18 — newer releases require Node 22) builds via npm with `--legacy-peer-deps`.
  Val Ark mirrors a portable **Node 22** runtime (`scripts/tools/node.sh`, under
  `tools/<platform>/node`) and the service prefers it, so chat runs with its own Node
  regardless of the host version. `scripts/tools/chat.sh` mirrors source; `chat.sh start`
  builds in-place on first run (one online build), fully offline after. No Redis — The
  Lounge uses sqlite.
- **Bind:** ngIRCd → `VALARK_BIND:6667`, defaulting to `127.0.0.1` (The Lounge is the
  supported entry point; set `VALARK_BIND=0.0.0.0` to let native LAN IRC clients connect —
  the script warns, since native IRC is plaintext); The Lounge web → `127.0.0.1:9000`,
  reached only via the proxy.
- **First run:** auto-creates a private-mode admin account and saves a generated 16-char
  password to a chmod-600 `admin-credentials.txt` in the chat state dir (not echoed to
  capturable logs); pin via `VALARK_CHAT_ADMIN_USER` / `VALARK_CHAT_ADMIN_PASS`.

### Mail — `/app/mail/` (port 1323)

Self-contained community email. **maddy** provides SMTP submission + IMAP + local delivery
in one static Go binary; **alps** is a lightweight webmail UI framed at `/app/mail/`.
Chosen because maddy is a true single static binary with a built-in user store (no
PHP/Node/DB runtime), and alps is a thin IMAP/SMTP web front-end.

- **Runtime deps:** none for the server (static Go binary, prebuilt for Linux arm64/x86_64).
  alps is source-only (SourceHut) and built with Go; until built, IMAP/SMTP clients
  (Thunderbird, K-9, etc.) still work and the script logs that webmail is disabled.
- **Bind:** maddy IMAP + submission → `VALARK_BIND` (default `0.0.0.0`). The privileged
  defaults 143/587 auto-shift to **1143/1587** when not run as root (pin via
  `VALARK_MAIL_IMAP_PORT` / `_SUBMISSION_PORT`); local MX :25 only when root + `127.0.0.1`;
  alps web → always `127.0.0.1:1323`.
- **First run REQUIRES** creating an admin login + mailbox:
  `scripts/services/mail.sh creds create postmaster@valark.lan` then
  `scripts/services/mail.sh acct create postmaster@valark.lan`.

### Message Boards — `/app/forum/` (port 4567)

Async forums: categories, threads, announcements, and Q&A with accepted answers, built on
**NodeBB**. Chosen because it is a mature forum platform that runs entirely on the **Redis
Val Ark already mirrors** — no MongoDB, no second datastore.

- **Runtime deps:** NodeBB v4 requires **Node ≥22** (its `undici` dep crashes on older
  Node). Val Ark mirrors a portable Node 22 (`scripts/tools/node.sh`) and `forum.sh` runs
  NodeBB with it — no system Node 22 needed. Redis comes from the mirrored
  `tools/<platform>/redis` (the service auto-starts a localhost-only Redis on 6379 if none
  responds). `forum.sh start` is self-contained: it bootstraps NodeBB's `package.json`,
  runs `npm install --omit=dev --legacy-peer-deps`, and performs an unattended setup — no
  manual steps.
- **Bind:** always `127.0.0.1:4567`, whatever `VALARK_BIND` says (`forum.sh` pins
  `bind_address` in an existing config on every start too); internal Redis binds
  `127.0.0.1` only.
- **First run:** creates the admin account interactively, or unattended via
  `VALARK_FORUM_ADMIN_USERNAME` / `_PASSWORD` / `_EMAIL`. ActivityPub/federation, social
  login, and outbound webhooks are left disabled.

### Files & Pastebin — `/app/paste/` (port 8085)

Quick offline sharing: pastebin for text/code, file uploads (with optional encryption),
a URL shortener, and burn-after-reading/expiring pastas — all from **MicroBin**, one
self-contained static Rust binary (server + web client). Chosen for being a single
zero-dependency binary prebuilt for every platform, with telemetry and update-checking
that can be forced off.

- **Runtime deps:** none. Mirror with `scripts/tools/paste.sh`; the service auto-picks the
  host binary from `tools/<platform>/paste/microbin`. Stores everything in a local SQLite DB.
- **Bind:** always `127.0.0.1:8085`, whatever `VALARK_BIND` says.
  `MICROBIN_PUBLIC_PATH=/app/paste/` so links resolve behind the proxy.
- **First run:** auto-generates HTTP Basic creds (user `valark`) plus a separate admin
  password (user `admin`), saved to `<dataDir>/credentials.txt` (chmod 600); override via
  `PASTE_AUTH_USER` / `PASTE_AUTH_PASSWORD` / `PASTE_ADMIN_PASSWORD`. Pastas default private.

### Git Forge — `/app/gitea/` (port 3300)

The forge that replaces GitHub the day it goes dark (#346): git hosting over HTTP, issues,
pull requests with review, wikis, releases and built-in package registries (npm, PyPI,
Cargo, Go, Debian, OCI, generic), all from **Gitea**, one static Go binary with SQLite.

- **Mirror:** `scripts/tools/gitea.sh` fetches the official binaries from `dl.gitea.com`
  (latest from its `version.json`, the pin offline) for linux-x86_64, linux-arm64,
  macos-arm64 and windows-x64, checks each against upstream's `.sha256`, and writes an
  `INSTALL.txt` beside it. It is version-gated, so the weekly loop refresh moves it to new
  releases. `verify.sh` runs the host's copy with `--version`.
- **Runtime deps:** `git` on the host (Gitea shells out to it). Gitea refuses to run as root.
- **Bind:** always `127.0.0.1:3300` (`VALARK_GITEA_PORT`), whatever `VALARK_BIND` says; SSH is
  off, so clones and pushes go over HTTP through the proxy. `ROOT_URL` carries `/app/gitea/`
  and the proxy strips that prefix. The proxy passes the browser's `Host` through (and sets
  `X-Forwarded-Proto` from the listener), so clone URLs and avatars point at the address
  people actually used (`PUBLIC_URL_DETECTION = auto`).
- **`ROOT_URL` (set `VALARK_GITEA_ROOT_URL` on a real box):** pages follow the browser, but
  links made outside a browser request use `ROOT_URL`: webhook payloads, the push hints git
  prints, and other absolute URLs Gitea stores or sends. Without the knob it defaults to the
  box's own address the way the UI picks it: `<name>.local` while `state/mdns.json` says the
  name is announced, else the LAN IP, on `VALARK_WEB_PORT`. That can change (DHCP, a renamed
  box), so pin the address people use, e.g. `VALARK_GITEA_ROOT_URL=http://ark.example:3000`.
- **Config:** `gitea.sh` regenerates `state/services/gitea/custom/conf/app.ini` (mode 600) on
  every start: SQLite, `INSTALL_LOCK`, `OFFLINE_MODE` (no CDN assets, Gravatar off), no
  mailer, no update checker, no federation, Actions off, packages on, header (reverse-proxy)
  auth off, only loopback trusted as a proxy. Secrets are generated once into `secrets.env`
  (mode 600); the data dir is mode 700 (`gitea.db` holds the password hashes). `VALARK_GITEA_REQUIRE_SIGNIN=1` hides public repos from
  signed-out visitors.
- **Accounts:** self-registration is **off**. The host creates logins with
  `scripts/services/gitea.sh adduser <name> [password]`, or the Community page's admin-only
  "Create a login" form (`POST /api/service/adduser`). The **first** login created is the site
  admin. Without a password, Gitea generates one (`--random-password`, so it is never on a
  command line), it is printed once and must be changed at first sign-in. A password the host
  types is on Gitea's command line while `adduser` runs, as with chat and mail.
- **Same-origin rich content (raises #327).** Gitea renders a lot of user-written content
  inside its own pages: Markdown in READMEs, issues, PRs and wikis, rendered notebooks and
  CSV, Mermaid diagrams, code previews. Its sanitizer is good, but those pages are not
  sandboxed: they are Gitea's UI and share the Val Ark origin. A sanitizer bypass there would
  run as the Val Ark UI, which is a larger surface than the other sub-apps, so #327 (each
  sub-app on its own origin) matters more once Gitea is enabled.
- **Not done yet (#346 follow-up):** seeding the package registries from the package
  caches. The registries start empty; publish to them with the usual clients
  (`npm publish --registry …/app/gitea/api/packages/<owner>/npm/`, `twine`, `cargo`, …).
  The mirrored source bundles can be imported: see the next section.

### Source bundles in the forge (#387)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/lock-dark.svg">
  <img src="img/story/lock-light.svg" width="100%" alt="Storybook scene: The lock to the harbour. A canal lock seen from the side. On the left, low water: the shelf, where sealed barges wait, one per git bundle that git_bundle_mirror.py wrote. A check house beside the lock, on stone piers, stamps each one; a barge with no valid .source.json, a size or sha256 that differs from it, or a bundle git cannot read in full or that fails git fsck is turned away and stays on the shelf. In the lock the water rises and lifts the next barge: at most 20 per cycle, each repo is made in the mirror organisation, its branches and tags are pushed, and it is archived, so it is read-only. On the right, high water: the harbour, Gitea, where each repo is moored open with a padlock. Browse it at /app/gitea/mirror. In Open mode a laptop on the LAN clones it with git clone http://&lt;ark&gt;:3000/app/gitea/mirror/owner--repo.git; in Passworded or Accounts mode you browse it signed in to the Ark and clone it on the box itself. A boat the importer did not make is never touched; a newer bundle comes back through the lock; an unchanged one costs one look and no changes. A bundle that would leave less than twice its size plus the reserve free waits. It is switched on with VALARK_GITEA_IMPORT=1.">
</picture>

`scripts/lib/git_bundle_mirror.py` keeps full-history git bundles of the upstream repos in
`data/source-repos.tsv` (see [TOOLS.md](TOOLS.md#content-mirrors)). A bundle is one sealed
file: you can clone it, but you cannot browse or search it. The importer puts each bundle into
Gitea as a normal repo, so people on the LAN can read the code and search it in the web UI,
and clone it (see "Clone one" below for what each Use Mode allows).

**What it does.** For each `<owner>/<repo>.bundle` in the bundle folder:

1. It checks the bundle first, in this order:
   - a valid `.source.json`, with the same size and sha256 as the bundle;
   - a passing `git bundle verify`;
   - a full read: `git fetch` from the bundle into a bare temporary repo (verify alone passes a
     truncated bundle);
   - `git fsck --strict` on that copy, which checks every object and refuses things like a
     `.git` entry inside a tree. (`fetch.fsckObjects` is also on, but git before 2.46, as on
     Ubuntu 24.04 and 22.04, ignores it for bundles, and plain `fsck` only warns.)

   A bundle that fails any of these is skipped, with the reason in the summary, and nothing is
   created in Gitea. Bundles with no `.source.json` are **UNVERIFIED**: run
   `git_bundle_mirror.py verify --dest DIR --adopt` first. `.part` files are ignored. On a very
   large repo the fsck takes a while and needs memory to match (minutes and a few GB of RAM for
   something the size of the Linux kernel); it counts against the same time limit.
2. It makes the repo `<owner>--<repo>` in the `mirror` organisation (it creates the
   organisation the first time). A name Gitea would not accept (odd characters, a name ending
   in `.git`, too long, or one that only differs in upper/lower case from another) gets a short
   hash on the end instead, for example `odd--my.repo.git-1a2b3c4d`.
3. It pushes the bundle's branches and tags, sets the default branch, turns issues, wiki,
   pull requests and projects off, and **archives** the repo. An archived repo is read-only:
   nobody can push to it, open issues or change it. If anything fails after the importer
   opened a repo, it archives it again before it moves on.

**Switch it on.**

1. Run Gitea: add `gitea` to `VALARK_SERVICES` (see [Git Forge](#git-forge--appgitea-port-3300)).
2. In `.env`, set:

   ```bash
   VALARK_GITEA_IMPORT=1
   VALARK_GITEA_IMPORT_BUNDLES=/path/to/the/bundle/folder   # what git_bundle_mirror.py mirror --dest wrote
   ```

3. The loop runs it as step `7d` every cycle. To run it now:

   ```bash
   scripts/services/gitea.sh import --bundles /path/to/the/bundle/folder
   ```

The first run makes a Gitea bot account, `valark-import`, and an API token for it, named
`valark-bundle-import`, with Gitea's own command line. The token can only write organisations
and repos. It is kept in `state/services/gitea/import.token` (mode 600), never printed, never
put on a command line (git gets it through environment variables) and only sent to Gitea on
the box: the importer follows no redirects and refuses a plain-http `VALARK_GITEA_URL` that
is not `127.0.0.1`. The bot owns the `mirror` organisation and its repos. It cannot sign in to
the web pages.

- If an account named `valark-import` already exists and is **not** a bot (someone's login),
  no token is made: set `VALARK_GITEA_IMPORT_USER` to another name.
- If Gitea rejects the token (revoked, or Gitea's database was reset), `gitea.sh import` makes
  a new one and runs again. Gitea 28.4 has no command to delete a token, and its API needs a
  password to do it, which a bot does not have. So the new token gets a dated name, and the
  step prints how a site admin removes the old one:
  `curl -u <admin> -X DELETE http://127.0.0.1:3300/api/v1/users/valark-import/tokens/valark-bundle-import`.

**Where the repos appear.** In Gitea under the `mirror` organisation: open Git in the web UI
(`/app/gitea/`), then `/app/gitea/mirror`. Search finds them like any other repo.

**Clone one.** What works depends on the Ark's Use Mode and on `VALARK_GITEA_REQUIRE_SIGNIN`:

| Use Mode | `VALARK_GITEA_REQUIRE_SIGNIN=0` (default) | `VALARK_GITEA_REQUIRE_SIGNIN=1` |
|----------|-------------------------------------------|---------------------------------|
| **Open** | Browse in any browser on the LAN; `git clone` from any laptop on the LAN. | Browse after signing in to Gitea; clone with a Gitea login (`http://<login>@…`, git asks for the password). |
| **Passworded / Accounts** | Browse in a browser that is signed in to the Ark. `git clone` from a laptop does **not** work: the Ark's read-wall guards `/app/`, and git has no Ark session. Clone on the box itself. | As on the left, plus a Gitea login. |

From a laptop on the LAN (Open mode), use the Ark's address and web port, the same one you
open the web UI with:

```bash
git clone http://ark.example:3000/app/gitea/mirror/git--git.git
cd git--git
git log --oneline -5
```

On the box itself (any mode; the box counts as the Admin):

```bash
git clone http://127.0.0.1:3000/app/gitea/mirror/git--git.git
```

The copy is read-only on the Ark. To work on it, push your clone to a repo of your own (in
Gitea or elsewhere). The bundle itself is another way in, in any mode: copy
`<owner>/<repo>.bundle` and `git clone repo.bundle`.

**Refresh.** Each run looks at every bundle's size, modified time and the sha256 in its
`.source.json`. An unchanged bundle costs one look and makes no changes in Gitea. When
`git_bundle_mirror.py` writes a newer bundle, the next run un-archives the repo, pushes the new
branches and tags (a branch that is gone from the bundle is deleted in Gitea too), and archives
it again. A bundle that leaves the folder is forgotten, but its repo stays in Gitea.
When upstream renamed its default branch (`master` to `main`), Gitea will not delete the old
default, so the importer pushes the new branches first, moves the default, then removes the old
branch.

**Safety.** No code from a bundle runs: it is only fetched into a bare temporary repo, with
git hooks off, nothing checked out, and no user or system git config or credential helper. The importer only touches repos it made. Each one
carries the `valark-bundle-import` topic, and a repo of the same name without it is left
alone and reported. The organisation must carry the importer's mark in its description too:
if someone else already made a `mirror` organisation, nothing is written. Pick another name
with `VALARK_GITEA_IMPORT_ORG`. After a lost state file, a repo whose website is another
source's URL is also left alone. A repo the importer created but could not mark yet (the
topic call failed) is recorded in the state file and finished on the next run.

**Limits.**

- At most `VALARK_GITEA_IMPORT_MAX` (default 20) imports or refreshes per run, and no new one
  starts after `VALARK_GITEA_IMPORT_BUDGET_S` (default 900 s). The rest wait for the next
  cycle. `VALARK_GITEA_IMPORT_TIMEOUT` (default 1800 s) is a hard limit: every git command is
  held to it, and a run that is stopped anyway cleans up and re-archives the repo it was on.
  A bundle that was cut off goes to the back of the next run's queue, after the others.
- **Disk:** each repo takes about as much space in Gitea as its bundle, on the same data disk.
  While it imports, a temporary copy of about the same size sits in
  `state/gitea-import.tmp/` (removed after each bundle, and at the next start if a run was
  killed). So a bundle is only started when the disk has at least **2 x its size + the Ark's
  reserve** free; otherwise it waits (deferred, with the reason). The repos live under
  `state/services/gitea/`, which `VALARK_MAX_GB` does **not** count: only the reserve holds
  them back, so on a box with a footprint cap leave room for them yourself.
- A big bundle can take minutes to push. The first import of the full catalog takes many cycles.
- Gitea not running: the step says so in one line and does nothing.
- One bad bundle never stops the others. The run ends with a summary: imported, refreshed,
  unchanged, skipped, failed and deferred, with a reason for each skipped or failed bundle.
  Exit codes: `0` done, `2` some bundle failed, `3` work left for the next run, `77` Gitea
  rejected the token. One import runs at a time (`state/gitea-import.lock`).
- `python3 scripts/lib/gitea_import.py status` prints "N source repos browsable in Gitea";
  `python3 scripts/lib/gitea_import.py names --bundles DIR` shows the name each bundle gets.
- The log of each loop run is `state/logs/gitea-import.log` (past 1 MiB it moves to
  `gitea-import.log.1`, replacing the older one); the state is `state/gitea-import.json`.

### File relay — croc (ports 9009-9013, no web page) (#360)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/tubes-dark.svg">
  <img src="img/story/tubes-light.svg" width="100%" alt="Storybook scene: The tube post. A pneumatic-tube post room in cutaway. On the left the sender&#x27;s desk and laptop (croc --relay &lt;ark&gt;:9009 send), on the right the receiver&#x27;s (the same relay and password, plus the code phrase). Between them stands the Ark&#x27;s junction cabinet, the croc relay, with five numbered brass ports, 9009, 9010, 9011, 9012, 9013, and a padlock on its door: the relay password (--pass), so only your LAN&#x27;s people use it. Sealed capsules, banded and locked because the data is encrypted end to end, travel through glass tubes from the sender into the cabinet and out to the receiver. The code phrase crosses the room by word of mouth, never through the tubes. Up in the corner the internet&#x27;s public relay is crossed out: not needed. Enable it with VALARK_SERVICES=&quot;... croc&quot;; scripts/services/croc.sh creds prints the address and password.">
</picture>

[croc](https://github.com/schollz/croc) sends a file or a folder from one computer to another:
the sender gets a code phrase, the receiver types it, and the data is encrypted end to end.
The two sides meet through a relay, normally a public one on the internet. `scripts/services/croc.sh`
runs that relay on the Ark, so it keeps working on a LAN with no internet.

- **Enable:** add `croc` to `VALARK_SERVICES` in `.env`; the loop starts it and restarts it if it
  dies. By hand: `scripts/services/croc.sh start | stop | restart | status | creds`.
- **Program:** the croc the developer stack already mirrors (Library > Developer stack > croc), the
  newest release for this box, unpacked once under `<state>/services/croc/bin/`. Nothing is
  downloaded. (`VALARK_CROC_BIN` points at another copy.)
- **Ports:** TCP 9009 to 9013 (`VALARK_CROC_PORTS`), on `VALARK_BIND` like mail's and IRC's
  protocol ports (default `0.0.0.0`, every interface; `127.0.0.1` keeps it host-only, and `status`
  says so). Clients name the first port.
- **Password:** made on first start and kept in `<state>/services/croc/credentials.txt` (mode 600);
  `croc.sh creds` prints it with the commands to use. The relay is handed it in the environment,
  so it never shows in the Ark's `ps`; the client commands below do the same on Linux and macOS.
  The relay only carries data that is already encrypted end to end; the password stops other
  people from using it as theirs. It listens on every interface (the LAN, and Tailscale or a
  public interface if the box has one); `VALARK_BIND=127.0.0.1` keeps it host-only.
  `VALARK_CROC_PASS` sets your own (letters, digits, `.`, `_`, `-`).
- **Send and receive** (croc for every platform is in the developer stack, with a guide).
  On Linux and macOS:

  ```
  CROC_PASS=<password> croc --relay <ark address>:9009 send bigfile.iso
  CROC_PASS=<password> CROC_SECRET='<code phrase>' croc --relay <ark address>:9009
  ```

  The first line sends and prints a code phrase; the second receives on the other machine.
  Current croc (11.x) refuses a code typed on the command line on Linux and macOS (it must
  come in `CROC_SECRET`), even though the sender prints it that way. On Windows, put
  `--pass <password>` after the relay and the code at the end:
  `croc --relay <ark address>:9009 --pass <password> <code phrase>`.

### Mesh VPN control server — Headscale (port 8444 + 3478/udp, no web page) (#350)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/switchboard-dark.svg">
  <img src="img/story/switchboard-light.svg" width="100%" alt="Storybook scene: The exchange. A telephone exchange switchboard seen face on: the Ark running Headscale, the control server Tailscale clients log in to. Each machine has a lit &quot;online&quot; lamp, a brass jack and a name card with its tailnet address (laptop 100.64.0.1, phone 100.64.0.2, desktop 100.64.0.3, the Ark 100.64.0.4). The operator connects them with patch cords; a reusable join key (authkey, valid 24h) hangs on a hook, and a side jack is the built-in DERP relay, the party line machines fall back on when no direct path works. Below, a laptop and a desktop, once introduced, talk directly: WireGuard, peer to peer, encrypted end to end. Up in the corner the internet control server is crossed out: not needed. Enable it with VALARK_SERVICES=&quot;... headscale&quot;; scripts/services/headscale.sh authkey prints the tailscale up command.">
</picture>

[Tailscale](https://tailscale.com) joins your machines into one private network, but its apps
log in to Tailscale's control server on the internet; offline they cannot. [Headscale](https://github.com/juanfont/headscale)
is an open-source control server you run yourself. `scripts/services/headscale.sh` runs it on the
Ark, so the Tailscale apps the Ark mirrors (Library > Software > Tailscale) form a mesh VPN on a
LAN with no internet at all.

- **Enable:** add `headscale` to `VALARK_SERVICES` in `.env`; the loop starts it and restarts it
  if it dies. By hand: `scripts/services/headscale.sh start | stop | restart | status | authkey [user] | nodes`.
- **Program:** `scripts/tools/headscale.sh` mirrors it to `tools/<platform>/headscale/` (Library >
  Software > Headscale; `download-tools.sh all` and the weekly refresh keep it current, each file
  sha256-checked against upstream); the developer stack holds it too (Library > Developer stack >
  headscale). The newest of the two is copied under `<state>/services/headscale/bin/`; the
  service itself downloads nothing. The version
  is pinned on first start: headscale updates its database on start with no way back, so a newer
  mirrored release is used only after `headscale.sh upgrade`, which backs the database up first.
  (`VALARK_HEADSCALE_BIN` points at another copy.)
- **Ports:** HTTPS on TCP 8444 (`VALARK_HEADSCALE_PORT`; 8443 is the Ark's own HTTPS) and the
  built-in relay's STUN on UDP 3478 (`VALARK_HEADSCALE_STUN_PORT`), on `VALARK_BIND` (default
  `0.0.0.0`, every interface). Metrics and gRPC stay on `127.0.0.1`.
- **Offline by design:** the built-in DERP relay is on and no public relay map is fetched, so
  when two machines cannot reach each other directly they relay through the Ark, never the
  internet. Update checks and log upload are off. State (SQLite database, keys, the generated
  `config.yaml`) is in `<state>/services/headscale/` (mode 700); the control socket is in a
  private `/tmp/valark-headscale-<uid>/`.
- **TLS:** the certificate comes from the Ark's local CA ([ENCRYPTION.md](ENCRYPTION.md)). Each
  client must trust that CA once: download it from `https://<ark>:8443/ca.crt` and add it to the
  system's trusted certificates.
- **Login URL:** chosen on first start as `https://<LAN IP>:8444` (the certificate covers it) and
  kept in `<state>/services/headscale/server_url`, so a new DHCP address does not silently move
  every machine; `status` warns when that address is no longer the box's. A fixed address (a DHCP
  reservation) avoids the problem. `VALARK_HEADSCALE_URL` (https only) sets it, e.g. a name your
  clients resolve that is in the certificate (`valark.lan` and the box's hostname are). Changing
  it means every machine logs in again. With no LAN address found, it refuses to start rather
  than offer a loopback URL.
- **Who can reach what:** there is no access policy, so every machine on this tailnet can reach
  every port of every other one, and anyone holding a join key can join until it expires.
- **Join a machine:** `scripts/services/headscale.sh authkey` makes the user `ark` (or the one
  you name) if needed, and prints a reusable key, valid 24 hours (`VALARK_HEADSCALE_KEY_TTL`), and
  the command to run on each machine with the mirrored Tailscale installed:

  ```
  sudo tailscale up --login-server https://<ark>:8444 --auth-key <key>
  ```

  `headscale.sh nodes` lists the machines. MagicDNS names them `<machine>.ark.internal`
  (`VALARK_HEADSCALE_DOMAIN`).
- **Tested** with headscale 0.29.7 and the mirrored Tailscale 1.104.7 on Linux: two clients
  joined with one key, got 100.64.0.1 and 100.64.0.2, and pinged each other by name.

### Container registry — distribution (port 5000, no web page) (#348)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="img/story/vending-dark.svg">
  <img src="img/story/vending-light.svg" width="100%" alt="Storybook scene: The vending machine. A vending machine in a hallway, seen face on: the Ark&#x27;s container registry on port 5000. Behind its glass, rows of slots hold images such as postgres, redis, nginx, n8n, open-webui, ollama, gitea, milvus, python (the curated set in data/container-images.tsv, once seeded), each pulled as &lt;ark&gt;:5000/&lt;name&gt;; the coin slot is docker pull, and a pulled image drops into the tray, every layer&#x27;s digest checked. The front is locked and the display reads READ-ONLY: no pushes. A card says it is restocked from the back: scripts/container-images.sh pull fetches the curated images, and registry.sh seed pushes them, writable on 127.0.0.1 only while it runs, then locked again. On a hook hangs the key, the Ark&#x27;s CA certificate, which each client puts in /etc/docker/certs.d/&lt;ark&gt;:5000/. Docker Hub on the internet is crossed out. Enable it with VALARK_SERVICES=&quot;... registry&quot;; scripts/services/registry.sh status prints each machine&#x27;s setup.">
</picture>

`docker pull` talks to a registry, normally Docker Hub on the internet. `scripts/services/registry.sh`
runs the open-source registry ([distribution](https://github.com/distribution/distribution)) on the
Ark, so machines on a LAN with no internet can `docker pull <ark>:5000/<image>`. The Docker client
itself comes from Library > Software > Docker.

- **Enable:** add `registry` to `VALARK_SERVICES` in `.env`; the loop starts it and restarts it if
  it dies. By hand: `scripts/services/registry.sh start | stop | restart | status | config`.
- **Program:** the registry the developer stack mirrors (Library > Developer stack > distribution),
  the newest release for this box that is already unpacked or whose `.sha256` beside it matches
  (a check against a damaged download: the sha256 comes from the same mirror). A newer release
  that can't be checked is skipped, so it never stops the one that runs today. Linux only:
  upstream publishes no macOS build.
- **Port and TLS:** HTTPS on 5000 (`VALARK_REGISTRY_PORT`), on `VALARK_REGISTRY_BIND` (default
  `VALARK_BIND`, default `0.0.0.0`, every interface), with the certificate from the Ark's local
  CA ([ENCRYPTION.md](ENCRYPTION.md)). Docker refuses a plain-http registry unless each client
  is reconfigured, so instead each machine trusts the Ark's CA for this one registry: copy
  `ca.crt` (from the Ark's web page, `/ca.crt`, or a USB stick) to
  `/etc/docker/certs.d/<ark>:5000/ca.crt`. First check it: every Ark's CA has the same name, so
  compare `openssl x509 -noout -fingerprint -sha256 -in ca.crt` with the fingerprint
  `registry.sh status` (or `scripts/lib/tls.sh info`) prints on the Ark. Use the Ark's IP address
  (or `valark.lan` if your DNS has it): the certificate does not cover a `.local` name.
- **Read-only by default.** The registry has no accounts here. `VALARK_REGISTRY_WRITABLE=1` (in
  `.env`) opens pushes only on a loopback bind (`VALARK_REGISTRY_BIND=127.0.0.1`), so the Ark
  fills it from itself; taking pushes from the LAN needs `VALARK_REGISTRY_WRITABLE_LAN=1` too,
  knowingly: anyone who reaches the port could then push, and fill the disk. Turning writes off
  in `.env` takes effect at the loop's next cycle: `start` restarts the registry when the mode
  it runs in differs, and `status` shows both. Deletes are off; abandoned uploads are purged
  after 24 hours. Images live in `<state>/services/registry/data` (`VALARK_REGISTRY_DATA` moves
  them to a bigger disk), which the librarian's `VALARK_MAX_GB` does not count.
- **Filling it (#381):** `data/container-images.tsv` is a curated set (base images, Python, Node,
  Postgres, Redis, nginx, Vaultwarden, Gitea, Uptime Kuma, Ollama, Open WebUI, n8n, Milvus;
  about 13 GB for both platforms, compressed). `scripts/container-images.sh pull` fetches each for
  linux/amd64 and linux/arm64 with `scripts/lib/oci_pull.py` (no Docker; every blob checked
  against its sha256; an image already current is not fetched again; it stops before leaving
  less than `VALARK_CONTAINER_RESERVE_GB`, default 20, free) into `<installers>/containers/`.
  Each archive also loads on its own with `docker load -i`. Then `scripts/services/registry.sh
  seed` pushes them all (`scripts/lib/oci_push.py`: both platforms under one tag, blobs the
  registry has skipped). It holds the registry's start lock throughout, runs it writable on
  127.0.0.1 only while it pushes, and then puts it back as configured (running on its own
  address and mode if it was running, stopped if not), also after a failed push, Ctrl-C or a
  SIGTERM. LAN pulls pause meanwhile; a loop start that comes along waits 30 s for the lock and
  then skips that cycle, and `stop` waits 10 s.
  `scripts/container-images.sh status` shows what is pulled. After that, on any LAN machine:
  `docker pull <ark>:5000/postgres:17`.
- **Tested** with registry 3.1.2 through its HTTP API (no Docker daemon on the test box): a push to
  the read-only registry was refused (405), a push with `VALARK_REGISTRY_WRITABLE=1` was accepted,
  turning writes off in `.env` refused the next push after `start`, the image pulled with every
  digest checked, and an IPv6 bind (`::1`) started.

## Security Model

> A full multi-agent security audit of Val Ark (repo secrets, the reverse proxy, service
> scripts, runtime posture, web-UI XSS, and network/filesystem exposure) lives in
> [`SECURITY-AUDIT.md`](SECURITY-AUDIT.md). It confirmed the app/proxy layer is sound and the
> repo is secret-free; the residual risks are **host-level** (NFS export scope + FUSE-disk
> permissions) and need operator action with `sudo` — start there.

This layer is built for a **trusted offline LAN/mesh, not the internet**. The posture is
explicit and uniform across all the services:

- **LAN/mesh-only binding.** Web UIs always bind `127.0.0.1` and are reachable only
  through the Val Ark reverse proxy (one origin, over HTTP or the local-CA HTTPS
  listener), so the upload sandbox, the read-wall and the internet-peer refusal always
  apply. `VALARK_BIND` never moves a web UI onto the LAN (#317). Protocol ports that
  must face users honour `VALARK_BIND`: mail's IMAP 143 + submission 587 default
  `0.0.0.0` for the LAN, while native IRC 6667 defaults `127.0.0.1` (it is plaintext — web
  chat rides the proxy). Set `VALARK_BIND=127.0.0.1` in `.env` for host-only. None of this
  is intended to be port-forwarded to the public internet.
- **No internet relay or federation.** chat has zero `[Server]` blocks (no server-to-server
  linking, no link prefetch). mail's config has no `target_remote`/relay, so any non-local
  recipient is rejected (`501 5.1.8 only local delivery is allowed`) — mail physically
  cannot leave the box. forum keeps ActivityPub/social-login/webhooks off. paste forces
  `MICROBIN_DISABLE_TELEMETRY` and `MICROBIN_DISABLE_UPDATE_CHECKING`. **Zero outbound calls
  at runtime.**
- **Auth required, always.** chat runs in private mode (login per user); mail mandates
  SASL/IMAP auth; forum requires login with a first-run admin; paste gates the whole
  instance behind HTTP Basic plus a separate admin password; gitea has registration off
  (the host creates logins), though public repos stay readable on the LAN unless
  `VALARK_GITEA_REQUIRE_SIGNIN=1`. First-run credentials are
  generated and saved to chmod-600 files in each service's state dir (or pinned via env) —
  operators should rotate them after first login.
- **Uploads can't act as the Val Ark UI (#317).** The sub-apps share the UI's origin, and
  the box's own browser counts as the Admin. So the proxy serves what *users* put in a
  sub-app inside a sandbox (`Content-Security-Policy: sandbox allow-scripts allow-forms
  allow-popups allow-downloads`, no `allow-same-origin`, plus `nosniff`): MicroBin's
  `/file/`, `/secure_file/`, `/raw/` and `/archive/`, NodeBB's `/assets/uploads/` and
  `/uploads/`, The Lounge's `/uploads/` and `/storage/`, alps' raw message parts, `/proxy`
  and `/bimi/avatar`, Gitea's raw and media files, attachments, release downloads,
  archives, raw wiki pages, `/render/`, `/api/packages/`, LFS objects and avatars (also
  under `/api/v1/repos/`), the container registry (`/v2/`), commit/PR/compare `.patch` and
  `.diff`, and `/{user}.keys` / `.gpg`, and any sub-app response that carries `Content-Disposition`. An HTML
  upload still opens, but as an opaque origin with no cookies, storage or API access. The
  sub-apps' own pages and assets are not sandboxed. The proxy keeps each sub-app's own CSP
  (only `frame-ancestors` is removed, so the frame works) and never forwards the Val Ark
  session cookie. It also drops a client's `X-Forwarded-*`, `Forwarded`, `X-Real-IP`,
  `X-WEBAUTH-*` and `Remote-User` headers (any spelling with `_`) and sets `X-Forwarded-For`
  to the real peer, for every sub-app and Kiwix, so an upstream that trusts loopback can't
  be handed a forged client address or a header login. As a second line, `/api/*` refuses writes and script reads (`fetch`/XHR)
  from a page under `/app/` or `/kiwix/`. **Still true:** an XSS bug in a sub-app's own UI
  runs as the Val Ark origin; only a separate origin per app would close that. The offline
  library already has one (#327): its own listeners, and `/api/*` refuses any request that
  names another origin.
- **Data on the data disk.** All config, credentials, and message history live under the
  Val Ark data tree at `state/services/<id>`, so they ride the same NFS-exportable disk and
  backups as the rest of the mirror.
- **Runs unprivileged.** Services run as the normal Val Ark user. The only privileged path
  is mail's optional MX on port 25, which is emitted only when running as root; submission
  + IMAP cover all community mail otherwise. Mail's LAN listeners offer STARTTLS via the
  Ark's own local CA (`scripts/lib/tls.sh`); with a cert present maddy refuses plaintext
  AUTH unless the client upgrades, falling back to `tls off` only if openssl is unavailable.

## Supervision & Configuration

**Supervision.** The community services are kept alive by the same self-healing loop that
already ensures `server.js` and `kiwix-serve` are up. `loop.sh once` runs
`scripts/services/<id>.sh start` for each *enabled* service every cycle (step 2d, right
after "ensure web server + kiwix up" in step 2b); `start` is idempotent — a no-op when a
service is already up — so a crashed or post-reboot service comes back without manual
intervention. `server.js` probes each service's internal port so the UI only offers
"Launch" when it is actually running. `scripts/services/<id>.sh status` gives each
service's process state, ports, data dir, and a liveness probe.

**Configuration** (all in the git-ignored `.env`):

| Key | Purpose |
|-----|---------|
| `VALARK_BIND` | LAN bind address for the protocol ports only: mail IMAP/submission (default `0.0.0.0`) and native IRC (default `127.0.0.1`). The sub-apps' web UIs always bind `127.0.0.1`, whatever it says (#317). `127.0.0.1` = host-only. |
| `VALARK_WEB_PORT` | The primary origin/port the shell + all `/app/<id>/` proxies are served on (default 3000; also reachable via `VALARK_WEB_EXTRA_PORTS`, the `VALARK_WEB_PUBLIC_PORT` redirect, and HTTPS on `VALARK_HTTPS_PORT`). |
| `VALARK_SERVICES` | Space-separated enable list, e.g. `"chat mail forum paste gitea"` (empty = none). |
| `VALARK_CHAT_ADMIN_USER` / `VALARK_CHAT_ADMIN_PASS` | Pin the chat admin login. |
| `VALARK_FORUM_ADMIN_USERNAME` / `_PASSWORD` / `_EMAIL` | Unattended forum admin creation. |
| `PASTE_AUTH_USER` / `PASTE_AUTH_PASSWORD` / `PASTE_ADMIN_PASSWORD` | Pin paste credentials. |
| `VALARK_GITEA_ROOT_URL` | The Ark origin for Gitea's `ROOT_URL` fallback (e.g. `http://ark.example:3000`; `/app/gitea/` is appended). |
| `VALARK_GITEA_REQUIRE_SIGNIN` | `1` = only signed-in users may browse the forge (default `0`). |
| `VALARK_GITEA_EMAIL_DOMAIN` | Domain for the placeholder addresses `gitea.sh adduser` gives (default `valark.lan`). |
| `VALARK_GITEA_IMPORT` | `1` = the loop imports the source bundles into Gitea, read-only (step 7d, default off). |
| `VALARK_GITEA_IMPORT_BUNDLES` | The bundle folder (`git_bundle_mirror.py mirror --dest`). Required for the import. |
| `VALARK_GITEA_IMPORT_ORG` / `_MAX` / `_BUDGET_S` / `_TIMEOUT` | Import organisation (`mirror`), repos per run (20), seconds before no new one starts (900), hard stop (1800). |

Per-service internal ports keep their documented defaults (9000 / 1323 / 4567 / 8085 / 3300) and
rarely need changing since they are localhost-only behind the proxy. When one is changed,
`server.js` reads the same key as the service script, so the proxy follows it:
`VALARK_CHAT_WEB_PORT`, `VALARK_MAIL_WEB_PORT`, `VALARK_FORUM_PORT`, `PASTE_PORT`, `VALARK_GITEA_PORT`.

---

See [ARCHITECTURE.md](ARCHITECTURE.md) for the overall system and the existing `/kiwix/`
proxy pattern, and [OFFLINE.md](OFFLINE.md) for the NFS-shared mesh these services ride on.
