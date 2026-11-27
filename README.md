# wt

Per-branch git worktrees, each served at its own real HTTPS hostname, locally.

```
wt up 1234
#   ✓ feat-some-branch (slot 1) at /repo/.worktrees/feat-some-branch
#     https://feat-some-branch.app.my-app.dev
#     start it: wt dev feat-some-branch
```

Several agents can then work on several PRs at once, each with a URL a browser
and a cookie treat exactly like production.

## How it works

Three facts do all the work, and together they mean **adding a branch generates
no configuration and reloads nothing**.

1. **Wildcard DNS**, once per project. dnsmasq's `address=/my-app.dev/127.0.0.1`
   matches at any depth, so every branch hostname resolves without an
   `/etc/hosts` entry. This is the one system-level change — `/etc/hosts` cannot
   do it at all, having no wildcards.

2. **The hostname is the upstream address.** A checkout's own Caddy binds a unix
   socket named after the branch slug, and the host-wide edge dials
   `unix/<dir>/{labels.N}.sock`. The branch is never named in any config file:

   ```caddyfile
   *.app.my-app.dev {
       tls internal
       reverse_proxy unix//run/user/1000/wt/my-app/{labels.3}.sock
   }
   ```

   Create the socket and the name answers; remove it and the name 503s with a
   message saying what to run. There is no registry, no port map, no generated
   snippet and no `caddy reload` in the branch path.

3. **One wildcard certificate per service.** With the branch as the *leftmost*
   label, `*.app.my-app.dev` covers every branch that will ever exist. Caddy's
   internal CA mints it, so certificates scale with your service count, not your
   branch count, and the CA is trusted once per machine.

The edge terminates TLS and maps a hostname to a socket — nothing else. Each
checkout runs the project's *own* Caddy behind it, so a branch preview behaves
identically to the main checkout, including whatever lives in that Caddyfile
(CORS, a CDN in front of some paths, static directories). The edge never needs a
project's environment, which is what makes several projects able to coexist.

## Install

```sh
mise install                      # caddy, bun, gh, jq
sudo nixos-rebuild switch         # after importing nixos/wt-dns.nix
```

`nixos/wt-dns.nix` carries the wildcard line. `nixos/wt-edge.nix` carries the
edge itself plus the one sysctl it needs
(`net.ipv4.ip_unprivileged_port_start = 0`, so Caddy can bind `:443` as your
user).

The edge is a **lingering** systemd *user* service, and the lingering is the
point: without it a user manager starts at first login and stops at the last
logout, so the service would not survive a reboot. With it, the edge starts at
boot with no session open and restarts on failure — set and forget.

It is deliberately not `services.caddy`. A system service runs as the `caddy`
user and so cannot reach the sockets at all: per-checkout proxies bind under
`$XDG_RUNTIME_DIR`, which is mode 0700 and yours, and Caddy creates its sockets
mode 0200 — so sharing the directory would not be enough either, and every
project would have to bind `|0660` and share a group. It would also mint
certificates from a different authority, since Caddy's local CA lives in its
data directory. `linger` was the only thing a system service was wanted for.

Nothing in your machine config needs to know which projects exist: it supervises
a Caddy reading `~/.config/caddy/Caddyfile`, and `wt init` registers a project by
writing one file into that directory's `conf.d`. If the service is present `wt`
uses it; if not, it starts an unsupervised Caddy itself.

## Try it without touching a real project

```sh
./demo/setup                      # a throwaway repo at /tmp/wt-demo
cd /tmp/wt-demo
wt init
wt up feat/blue && wt up feat/red
wt dev feat-blue                  # one terminal
wt dev feat-red                   # another
```

Then open `https://feat-blue.app.wt-demo.localhost` and
`https://feat-red.app.wt-demo.localhost`. The demo needs **no DNS setup**:
`.localhost` resolves at any depth through `nss-myhostname`.

## Using it on a project

Add a `.wt.sh` at the repo root — sourced shell, so a hook is just a function:

```sh
WT_PROJECT="my-app"
WT_DOMAIN="my-app.dev"
WT_SERVICES="front api admin"     # order is the port contract
WT_PORT_BASE=21000
WT_DEV_CMD="./dev"
WT_DOMAIN_front="my-app-public.dev"   # optional: a service on its own domain

WT_NAMESPACED="PGDATABASE DEV_S3_BUCKET"
wt_up_hook()   { createdb "$PGDATABASE" && migrate; }
wt_down_hook() { dropdb --if-exists "$PGDATABASE"; }
```

Then two changes in the project itself:

- **Its Caddyfile binds a socket and serves plain HTTP**, since the edge
  terminates TLS. Add `default_bind unix/{$WT_SOCK}` to the global block, and
  prefix each site address with `http://`. The prefix is not cosmetic and
  `auto_https off` is not a substitute — a bare hostname makes Caddy attach a
  TLS connection policy even with automatic HTTPS off, and the socket then
  answers plain requests with *"Client sent an HTTP request to an HTTPS
  server"*.
- **Its environment sources `.wt/env.sh`** when present, after its own domain
  exports so the branch values win.

`wt` generates `.wt/env.sh` by rewriting the exports the project already has,
rather than adding new ones:

| rule | example |
|---|---|
| `*_DOMAIN` gets the slug prefixed | `API_DOMAIN=feat-foo.api.my-app.dev` |
| `*_URL` follows its domain | `API_URL=https://feat-foo.api.my-app.dev` |
| `*_PORT` gets `+ slot*10` | `API_PORT=21012` |
| `WT_NAMESPACED` names get `_<slug>` | `PGDATABASE=app_feat_foo` |

Because an app's self-origin is normally derived from one variable, that is
usually all it takes for cookies, CORS, OAuth callback origins and vite's
`allowedHosts` to follow with no application change.

## Commands

| command | does |
|---|---|
| `wt init` | write this project's edge config, set up the main checkout, start the edge, trust the CA if needed |
| `wt up <pr\|branch>` | add a worktree, allocate a slot, write its env, run `wt_up_hook`, print URLs |
| `wt down <pr\|branch>` | run `wt_down_hook`, remove the worktree |
| `wt list` | slug, slot, whether the socket is live, URL |
| `wt dev [slug]` | run `WT_DEV_CMD` in a checkout with its env applied |
| `wt doctor` | check the five things that fail as an opaque browser error |

There is no `wt sync`. Nothing needs synchronising.

## Known limits

- **Slug length is capped at 32 characters**, by the socket path rather than by
  DNS: `sun_path` allows 108 bytes and the prefix already spends ~40. Longer
  branch names are truncated with a hash suffix. `wt doctor` reports the
  worst-case path length.
- **Third-party OAuth callbacks and webhooks cannot reach a branch hostname** —
  providers only accept registered redirect URLs. Use a tunnel.
- **Cross-subdomain session cookies would break branch isolation.** With the
  branch leftmost, two services of one branch share no ancestor more specific
  than the project domain, so a cookie scoped to the parent would leak across
  every branch. Keep cookies host-only. If a project needs cross-subdomain
  cookies, the hostname shape has to change and the wildcard certificates with
  it.
- **The edge is a single point of failure** for every local domain on the
  machine. The generated config is covered by `caddy validate` in
  `test/wt-test.sh` for that reason.
- **Shared infrastructure is shared.** Branches get a namespace inside one
  postgres, not their own instance, so conflicting migrations on two branches
  will collide.

## Tests

```sh
bash test/wt-test.sh
```

Covers slug sanitising and its socket-path bound, slot allocation, the generated
environment, and that Caddy accepts the generated edge config.

## Why bash

`wt` shells out to `git`, `gh` and `caddy` and formats hostnames; there is no
daemon and no reconciliation loop to write. `.wt.sh` is sourced shell with hook
functions, so any other language would have to shell back into bash to run them.
If it outgrows this, `bashly` handles the arg parsing and Go is the rewrite —
and the tool being this small is what keeps that cheap.
