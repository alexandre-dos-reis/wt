# `wt` — per-PR worktrees on real HTTPS, with no reconciliation loop

## Context

Today a local stack like `~/dev/ea-core` serves fixed hostnames: `.mise/source.sh`
enumerates one domain per service, `hostctl` writes each into `/etc/hosts`, and the
project's Caddy binds `:443` with a vhost per name and `tls internal`. Two limits
follow: a branch cannot be served (`/etc/hosts` has no wildcards, every hostname is
hand-written), and only one project can be up at a time, because `:443` has one owner.

The goal is several agents on several PRs at once, each in its own git worktree, each
reachable at `branch.app.project.dev` over trusted HTTPS, with no per-branch setup.
Built standalone in `~/dev/dev-worktree-agent-worflow`; `ea-core` is the first
consumer but nothing in the tool is specific to it.

Decisions made across review: wildcard DNS via NetworkManager's dnsmasq; Caddy's
internal CA, not public ACME; one shared infra instance with a per-branch namespace
inside it rather than duplicated services; a host-wide edge proxy rather than a
per-project one; and — after the "isn't this Kubernetes?" check — **no registry, no
config generation and no reload**, because the hostname can *be* the upstream address.

## The core idea: the hostname is the address

This is a service-discovery problem, so the trap is building service discovery:
a port allocator, a registry, a config generator and a reload loop. That is the
Kubernetes-shaped design, and it is avoidable.

Each checkout's inner Caddy binds a **unix socket** whose path contains the branch
slug. The edge's upstream is a placeholder over the matching hostname label, so the
edge never learns anything about any branch:

```caddyfile
*.api.everywhere-app.dev, *.admin.everywhere-app.dev, *.front.everywhere-app.dev {
    tls internal
    reverse_proxy unix//run/user/1000/wt/everywhere-app/{labels.3}.sock
}
```

A new branch creates a socket and is immediately routable. Deleting the worktree
removes the socket and the name stops answering. Nothing watches, generates or
reconciles. **Verified against caddy 2.11.4** (`caddy adapt`): the placeholder
survives into the upstream as `"dial": "unix//…/{http.request.host.labels.3}.sock"`
rather than erroring at provision time, so it resolves per request.

Sockets live under `/run/user/1000` — tmpfs, so a stale socket cannot outlive a
reboot, and no cleanup code is needed.

### Why not Kubernetes, Traefik, or an existing local proxy

- **k3d/kind + ingress**: every dev server would have to run in a container. This
  stack is deliberately native (mise toolchains, pitchfork, bun/vite HMR). The trade
  is ~150 lines of bash for Helm charts, per-branch image builds, and agents debugging
  a cluster instead of the app. `ea-core`'s Caddyfile also carries real application
  logic — the CDN-in-front-of-some-paths ordering, the `og` CORS block, the ERD
  `file_server` — which would become ingress annotations and lose its reasoning.
- **Traefik file provider**: auto-reloads, so it would save the reload call — but the
  design above has no reload call anyway, and Traefik has no equivalent of
  `tls internal`. That would mean mkcert and manual cert wiring, giving up the single
  biggest labor-saver, on a machine where Caddy's CA is already trusted.
- **localias / puma-dev / hotel**: hostname→port local proxies, close to the edge
  layer here, but they manage `/etc/hosts` (no wildcards → sudo per branch, the exact
  thing being avoided) and ship a second CA to trust.
- **pitchfork's proxy**: already evaluated and rejected in `CLAUDE.md:42` — one parent
  domain per checkout, `<project>.<tld>` is its own page, one hostname per daemon.

## What is irreducible

| piece | cost |
|---|---|
| wildcard DNS | one nix line per *project* |
| TLS for any branch | one `tls internal` site block per project |
| branch → upstream | zero — the placeholder above |
| inner service ports | lowest-free-slot numbering, ~15 lines |
| worktree + PR lifecycle | `gh pr view` + `git worktree add/remove` |
| per-branch resources | two hooks in the consuming repo |

The port allocator survives for one reason only: vite and bun dev servers cannot
reliably bind unix sockets, so the project's *inner* services still take TCP ports and
those must not collide across worktrees. It is pure arithmetic in a generated env
file, consumed by the project's own config, with no central registry and no Caddy
involvement.

## 1. Wildcard DNS — one-time system change

`/etc/nixos/configuration.nix`:

```nix
networking.networkmanager.dns = "dnsmasq";
environment.etc."NetworkManager/dnsmasq.d/wt-wildcard.conf".text = ''
  address=/everywhere-app.dev/127.0.0.1
  address=/boudous-et-cie.dev/127.0.0.1
'';
# The edge binds :443 as the user, not root.
boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 0;
```

`systemd-resolved` is inactive here and NetworkManager already owns
`/etc/resolv.conf`, so NM's own dnsmasq is the cheapest resolver: it reads
`/etc/NetworkManager/dnsmasq.d/*.conf` and points resolv.conf at itself. An
`address=/project.dev/` line matches at **any** depth, so it covers both
`api.project.dev` and `feat-foo.api.project.dev`.

One line per project at onboarding, never per branch. A single
`address=/dev/127.0.0.1` would need no edits ever, at the price of shadowing
`go.dev` and `web.dev` — not recommended.

After this, **`hostctl` leaves `[tools]` and `install:domains` is deleted.**

Shipped as `nixos/wt-dns.nix` to import. The tool never edits system config itself.

## 2. Hostname and certificate shape

`branch.app.project.dev` puts the branch in the **leftmost** label, so one wildcard
per service covers every branch forever:

| name | served by | cert |
|---|---|---|
| `api.project.dev` | main checkout's socket | `api.project.dev` |
| `feat-foo.api.project.dev` | the `feat-foo` worktree's socket | `*.api.project.dev` |

Certificates scale with the service count (static, enumerated in `source.sh`), never
with branch count. A wildcard matches exactly one label, which is why the branch must
stay leftmost — `api.feat-foo.project.dev` would need a cert per branch.

## 3. The edge

A user systemd service — no root, survives reboots:

```nix
# nixos/wt-edge.nix
systemd.user.services.wt-edge = {
  wantedBy = [ "default.target" ];
  serviceConfig.ExecStart =
    "${pkgs.caddy}/bin/caddy run --config %h/.config/wt/Caddyfile";
};
```

`~/.config/wt/Caddyfile` imports `~/.config/wt/conf.d/*.caddy`, one static file per
project written by `wt init` and then left alone. A `handle_errors` block turns the
no-socket 502 into "no worktree named X — run `wt list`".

User-level rather than NixOS `services.caddy` for one reason: the data dir is the
user's own, so the internal CA is the one `caddy trust` already reaches and the certs
trusted on this machine keep working. A system service needs the CA copied out of
`/var/lib/caddy` plus `security.pki.certificateFiles` plumbing with a chicken-and-egg
on first build.

The two-store trust dance (system store + the NSS store each Firefox-family and
Chromium browser keeps, hence `conda:nss`) now happens **once on the machine**, not
once per project. `.dev` is HSTS-preloaded, so there is no click-through and this step
is not optional.

## 4. Inside a checkout

Each checkout — main included — runs the project's own Caddy on its own socket with
that project's real config. This is what lets the edge stay ignorant of project env:
`{$API_PORT}` still resolves in the project's own process, so two projects cannot
collide on the name, and no template engine or JSON merging is needed. It also means
a branch preview behaves identically to main, including the parts that live in Caddy
rather than the app.

The project Caddyfile gains `default_bind unix/{$WT_SOCK}` in its global block
**and an `http://` prefix on each site address**:

```caddyfile
{
	default_bind unix/{$WT_SOCK}
}

http://{$DOMAIN} {
	reverse_proxy localhost:{$PORT}
}
```

CORRECTION to an earlier version of this plan, which claimed two global lines and
no per-site change: `auto_https off` is **not** sufficient. Measured with
`caddy adapt` — a bare hostname attaches a TLS connection policy to the listener
even with automatic HTTPS disabled, and the socket then answers plain requests
with "Client sent an HTTP request to an HTTPS server". Only the `http://` scheme
prefix drops the policy. For ea-core that is one prefix per site block.

`(local-tls)` loses `tls internal` and becomes `(common)` with just `encode gzip`.

`wt` writes `<checkout>/.wt/env.sh`, which `source.sh` sources when present. See the
next section — it is what makes the inner Caddy match branch hosts and the apps build
correct self-origins.

## 5. Branch-aware environment — one rule, not a list

The apps must believe they are served at the branch host, or cookies, CORS, OAuth
callbacks and vite's host check all break. In this stack that costs almost nothing,
because every origin already funnels through a single variable per service. The chain,
as it exists today:

```
[daemons.api] run = 'DOMAIN=$API_DOMAIN …'       # .mise/config.toml
  → apps/api/src/env.ts:85   URL: `https://${env.DOMAIN}`
    → packages/auth/src/options.ts:81-82   baseURL: url, trustedOrigins: [url]
      → better-auth's OAuth callbacks and verification links
  → apps/admin/vite.config.ts:12   allowedHosts: [process.env.DOMAIN!]
```

So `.wt/env.sh` rewrites the *existing* exports rather than adding new ones, and
everything downstream follows with **no application or config change**:

| rule | example |
|---|---|
| `*_DOMAIN` → prefix the slug | `API_DOMAIN=feat-foo.api.everywhere-app.dev` |
| `*_URL` → same, host part only | `OG_URL=https://feat-foo.og.everywhere-app.dev` |
| `*_PORT` → `+ slot*10` | `API_PORT=20012` |
| `WT_SOCK`, `WT_SLUG` | new, for the inner Caddy's `default_bind` |

The prefix rule is uniform and needs no per-service table: a subdomain service becomes
`<slug>.api.project.dev`, and an apex service — `FRONT_JOBS_DOMAIN=$JOBS_DOMAIN`, the
one exception in `source.sh` — becomes `<slug>.everywhere-jobs.dev`. Both keep the
branch leftmost, which is what the wildcard certs require.

Generated by reading the main checkout's own resolved env (`mise env --json`) and
applying the three rules, so adding a service to `source.sh` needs no change here.

### The actual special cases

- **Cookie scope must stay host-only.** `packages/auth/src/options.ts:88` deliberately
  sets no `crossSubDomainCookies` domain, so each branch host gets its own session for
  free. This is also a *constraint*: with the branch leftmost, two services of one
  branch share no ancestor more specific than `project.dev`, so a cross-subdomain
  session cookie could not be scoped to a branch and would leak across all of them.
  Turning that option on later would force the hostname shape to change.
- **Slug length is bounded by the socket path, not by DNS.** A DNS label allows 63
  characters, but `sun_path` caps a unix socket path at 108 bytes, and
  `/run/user/1000/wt/<project>/<slug>.sock` spends ~40 on the prefix. The failure mode
  is an obscure bind error, so `wt` caps the slug at 32 characters and appends a
  6-character hash when it truncates. The same cap keeps `PGDATABASE` under its own
  63-byte limit.
- **Third-party callbacks cannot work on a branch host.** OAuth providers and Dodo
  webhooks only accept registered redirect URLs. No env rewrite fixes this; the
  branch needs `ea tunnel` (ngrok is already in `[tools]`) or a provider-side wildcard.
  Known limit, documented in the skill rather than worked around.
- **Vite HMR** reaches the browser over `:443` at the edge, unchanged from today, so
  `server.hmr.clientPort` should need nothing. Unproven — it is in the e2e check
  below, since an extra proxy hop is exactly the kind of thing that breaks a websocket
  upgrade.

## 6. Per-branch namespaces inside shared services

`.wt.sh` in the consuming repo, sourced shell (as `source.sh` already is — no parser):

```sh
WT_DOMAIN="everywhere-app.dev"
WT_SERVICES="front api admin inngest emails"   # order is the port contract
WT_NAMESPACED="PGDATABASE DEV_S3_BUCKET TYPESENSE_PREFIX"
WT_DEV_CMD="ea dev"

wt_up_hook()   { createdb "$PGDATABASE" && ea database migrate; }
wt_down_hook() { dropdb --if-exists "$PGDATABASE"; }
```

Each name in `WT_NAMESPACED` is rewritten to `<base>_<slug_with_underscores>`, so
`ea-core`'s `DATABASE_URL` picks up the branch database with no change at all — it
already derives from `{{env.PGDATABASE}}`. Creating and destroying the resource is
repo-specific, so it lives in the hooks.

## Repo layout and commands

```
dev-worktree-agent-worflow/
  wt                      # one bash script
  nixos/wt-dns.nix
  nixos/wt-edge.nix
  skills/worktree/SKILL.md
  test/wt-test.sh         # assert-based, against a temp git repo
  README.md
  .mise/config.toml       # bash, caddy, gh, jq
```

| command | does |
|---|---|
| `wt init` | write the project's static edge file, start the edge if needed, `caddy trust` into both stores |
| `wt up <pr\|branch>` | `gh pr view --json headRefName` → `git worktree add .worktrees/<slug> --track origin/<branch>` → allocate slot → write `.wt/env.sh` → `wt_up_hook` → print URLs |
| `wt down <pr\|branch\|slug>` | `wt_down_hook` → `git worktree remove` |
| `wt list` | slug, branch, PR, slot, URLs, whether the socket is live |
| `wt dev [slug]` | exec `WT_DEV_CMD` in the checkout with `.wt/env.sh` applied |
| `wt doctor` | assert the preconditions, each with its fix |

No `wt sync`. There is nothing to synchronise.

`wt doctor` checks the four things that each fail as an opaque browser error: a branch
subdomain resolves to 127.0.0.1 (`getent hosts`), the edge CA is in the system store
and each NSS store, `:443` is bindable unprivileged, and the edge answers.

## Consuming-repo diff (ea-core)

- `.mise/Caddyfile`: global block gains `auto_https off` and `default_bind unix/{$WT_SOCK}`; `(local-tls)` → `(common)`, dropping `tls internal`; the `:443` sysctl `WARN` comment goes, since nothing in the repo binds `:443`.
- `.mise/source.sh`: one line sourcing `.wt/env.sh` when present, after the domain exports so a worktree's values win.
- `.wt.sh`: new, ~15 lines including the hooks.
- Remove `hostctl` from `[tools]` and `install:domains`. Wildcard DNS replaces both.
- `ea install certs` keeps its NSS logic, pointed at the edge CA, or delegates to `wt init`.
- `.gitignore`: `.worktrees/`, `.wt/`.

## Deliberately not built

- No per-worktree infra. Namespaces inside one instance, as decided.
- No process supervision added. `WT_DEV_CMD` runs in the agent's terminal, which also
  sidesteps pitchfork's `[daemons_settings] namespace` — not env-overridable, so two
  worktrees would collide on daemon IDs. **Confirming that is implementation step 1**;
  it is the main untested assumption left.
- No public ACME, no DNS-provider plugin, so mise's plain `caddy` suffices.
- No TOML/YAML config, no per-project envfile merging into the edge.
- No port hashing or registry. Lowest-free-slot cannot collide.

## Status: built and verified

Implemented in this repo and proven end to end against a two-branch demo: both
branches served concurrently over HTTPS with a certificate that verifies through
the system store (`curl` with no `-k`), each serving its own source, an unknown
branch answering 503 with a readable message, and zero config generation or
reloads in the branch path. `test/wt-test.sh` is 29 asserts, green.

Four defects the build surfaced, all fixed:

- `printf '%s'` without a trailing newline in four helpers. Slot files
  concatenated `0` and `1` into `01`, so every branch was handed slot 1; the
  same class turned label indices 3 and 2 into `{labels.32}`.
- `edge_conf` interleaved a piped subshell with plain `echo`s, so its output
  order was not deterministic under command substitution and Caddy rejected the
  result. Now assembled into one string.
- A second `wt dev` for a branch already running unlinked the *live* instance's
  socket on its way out, leaving the edge with ECONNREFUSED while an orphan kept
  serving stale keep-alive connections. `dev` now refuses to start a duplicate.
- `wt down` removed a worktree under its running dev server, orphaning a process
  that served a deleted checkout and held the port a later worktree would be
  given. `wt down` now refuses while the port is live.

## Original verification plan

1. **First, the one runtime fact not yet proven.** `caddy adapt` shows the socket
   placeholder reaching the dial string, but not that it dials correctly at request
   time. Start the edge, `python3 -m http.server --bind` on a unix socket at a slug
   path, `curl -k https://feat-foo.api.everywhere-app.dev`. If this fails the whole
   static-edge design collapses back to a generated `map` + `caddy reload`, so it is
   step one and nothing else should be built before it.
2. `bash test/wt-test.sh` — throwaway git repo, two branches. Asserts: slot allocation
   is lowest-free and survives `down` of a lower slot; slug sanitising turns
   `feat/Foo_Bar` into `feat-foo-bar`, and a 50-character branch truncates to 32 plus a
   hash so the socket path stays under 108 bytes; `WT_NAMESPACED` rewriting yields
   `mydb_feat_foo`; `.wt/env.sh` prefixes every `*_DOMAIN` and the host part of every
   `*_URL`, including the apex `FRONT_JOBS_DOMAIN` case, and offsets every `*_PORT`.
3. `nixos-rebuild switch`, then `getent hosts feat-foo.api.everywhere-app.dev`
   → `127.0.0.1`.
4. End to end in `ea-core`: `wt up <a real PR>`, `wt dev`, open
   `https://<slug>.front.everywhere-app.dev` in Zen — green padlock, no warning, the
   branch's code, and a public page served through the CDN hop, proving the inner
   Caddy's logic survived the extra layer. Edit a component and confirm HMR still
   applies it — the websocket now crosses two proxies. Sign in, and check the session
   cookie's domain is the branch host and that signing in on one branch does not
   authenticate another. Then a second PR and a second *project* at once; all resolve,
   none disturbs the others.
5. `wt down`, then `wt list` is empty, the branch database is gone, and the URL gives
   the `handle_errors` message rather than hanging.
