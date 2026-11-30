# wt — one worktree per agent

One git worktree per branch, each with its own URLs, ports and database:

    https://<branch>.<app>.my-project.test

    browser -> dnsmasq (*.my-project.test = 127.0.0.1)
            -> Caddy :443 (internal TLS) -> 127.0.0.1:<worktree port>
    mise + pitchfork: each worktree's daemons
    1 Postgres instance per project: 1 database per worktree

## Commands

    wt clone <url> [dir]                    bare repo in .bare + main checkout
    wt setup                                set up the current checkout
    wt create <branch> [--from <ref>]       new branch, worktree, set up
    wt ls
    wt rm <branch> [--force]                remove worktree + its resources
    wt help

`wt` is on the `PATH` inside the project (via mise). Outside an activated
shell: `mise exec -- wt ...`.

### wt clone <url> [dir]
Optional, and the only command that runs outside a repository: it replaces
`git clone`. The repository goes to `<dir>/.bare`, the main checkout to
`<dir>/<default branch>`, and later worktrees to
`<main checkout>.worktrees/`. The directory must be empty or must not exist.

Reads no project configuration, so any copy of `bin/wt` can clone any
repository — keep one at `~/.local/bin/wt` if you like.

### wt setup
Run in a checkout: reserves its name, runs `WT_SETUP`, starts `WT_DAEMONS`,
writes its Caddy routes and reloads Caddy. Prints the URLs. Run it in the main
checkout first, in each worktree after a machine restart, and again after a
failed setup.

### wt create <branch> [--from <ref>]
Creates the branch (default from `HEAD`), its worktree in
`<main checkout>.worktrees/<branch>`, and runs `wt setup` there. Prints the
directory to start your agent in.

Refuses a branch that already exists, locally or on `origin` as of the last
`git fetch`. `--from` must point at a ref containing `bin/wt`; it is not
tracked as upstream.

### wt rm <branch> [--force]
Runs `WT_TEARDOWN` (which drops the database), stops the daemons, removes the
route and the worktree. **Keeps the git branch.** Refuses to run with
uncommitted changes, unless `--force`. To reopen the branch later:

    git worktree add ../<project>.worktrees/<dir> <branch>
    cd ../<project>.worktrees/<dir>
    mise trust
    mise exec -- wt setup

## Install, once per machine

Requirements: a recent mise (tested: 2026.11.14), `caddy`, git, curl. mise
daemons are **experimental**.

In the Caddyfile, and create that directory, writable by you and readable by
Caddy:

    import /etc/caddy/sites/*.caddy

Your user must be able to write to the admin socket, e.g.
`admin "unix//run/caddy/admin.sock|0220"` with the right group — that grants
full control over Caddy. Then:

    caddy trust --address unix//run/caddy/admin.sock

DNS, macOS:

    brew install dnsmasq
    printf 'address=/my-project.test/127.0.0.1\nlocal=/my-project.test/\n' >> "$(brew --prefix)/etc/dnsmasq.conf"
    sudo brew services start dnsmasq
    sudo mkdir -p /etc/resolver
    echo 'nameserver 127.0.0.1' | sudo tee /etc/resolver/my-project.test

DNS, Linux with systemd-resolved — in the dnsmasq config:

    port=5354
    listen-address=127.0.0.1
    bind-interfaces
    address=/my-project.test/127.0.0.1
    local=/my-project.test/

then in `/etc/systemd/resolved.conf.d/my-project.conf`, and restart dnsmasq
then systemd-resolved:

    [Resolve]
    DNS=127.0.0.1:5354
    Domains=~my-project.test

In `~/.config/mise/config.toml`, only if the defaults in `mise.toml` do not
suit you, plus `NODE_EXTRA_CA_CERTS` with the absolute path of Caddy's
`root.crt` for Node (the demo needs it):

    [env]
    CADDYFILE = "/etc/caddy/Caddyfile"
    CADDY_ADMIN = "unix//run/caddy/admin.sock"
    CADDY_SITES_DIR = "/etc/caddy/sites"           # writable by you

- On macOS (Homebrew) the Caddyfile usually is `$(brew --prefix)/etc/Caddyfile`.
- `wt` runs `caddy reload` from the Caddyfile, which **replaces the whole
  active config**. Do not use this kit as is if you add routes through the JSON
  API or start Caddy with `--resume`.
- `{$VARIABLES}` in your Caddyfile must exist in your shell.
- The domain suffix is yours, set by `domain` in `mise.toml`, and resolved on
  this machine only. Prefer a reserved TLD — `.test` (RFC 2606) or
  `.localhost` (RFC 6761) — which nobody can ever register. With a real one
  (`.dev`, `.app`) the browser's secure DNS (DoH) bypasses local resolution and
  may reach someone else's server with your dev requests; `.dev` is also
  HSTS-preloaded, so no `http://` ever reaches Caddy.
- Type `https://` in the browser, or the address may be taken for a search.

## Install, once per project

Copy `mise.toml`, `bin/`, `AGENTS.md` and the `.gitignore` line to the root of
your project (plus `dev/` for the demo), merging with what you have. Then
**commit, and run `mise trust` and `wt setup` in the main checkout.**

Everything is configured in `mise.toml`; `bin/wt` holds only the logic. Adapt
`project` and `namespace` (same value, no dot: they name the pitchfork
namespace and the route file), `domain` (the URL suffix), the daemons,
`app:setup` and `app:teardown`. To add an application: its `_DOMAIN` / `_URL`, its daemon,
its block in `caddy:routes`, and a `-u NAME_PORT` in every application's
command.

`bin/wt` writes no name of your project: the four hooks it calls are named by
variables in `mise.toml`, which you can point at your own tasks. A missing one
stops `wt`, which prints the `[env]` block to copy.

| variable | value here | role |
| --- | --- | --- |
| `WT_SETUP` | `app:setup` | prepares this worktree: dependencies, migrations, resources outside the repo (here `db:create`) |
| `WT_TEARDOWN` | `app:teardown` | destroys what `WT_SETUP` created (here `db:drop`); called by `wt rm` |
| `WT_ROUTES` | `caddy:routes` | this worktree's Caddy blocks; `wt setup` extracts the URLs it prints from them |
| `WT_DAEMONS` | `apps` | daemon group each worktree starts (without Postgres) |

A project with no database keeps `bin/wt` as is: drop `[daemons.postgres]`, the
`db:*` tasks and the matching `depends`.

## On the application side
- Listen on 127.0.0.1, port `PORT`. No application receives another's port: to
  reach them use `FRONT_URL` / `API_URL` (with Vite, expose them under a
  `VITE_...` name). Vite proxy: `target: process.env.API_URL`,
  `changeOrigin: true`.
- Database: `$DATABASE_URL`. CORS: allow exactly `$FRONT_URL`.
- Cookies: no `Domain=my-project.test`, or they are shared across branches.
  With a registrable suffix the browser accepts it, so the mistake is silent.
- Vite: `server.allowedHosts: ['.my-project.test']`. If HMR fails:
  `server.hmr: { protocol: 'wss', clientPort: 443 }`.
- `.env` and other git-ignored files are not copied into the worktrees.
- Port separation applies to the daemons' environment. mise tasks and an
  agent's shell always see every variable.

## Postgres
One instance per project, declared in its `mise.toml` (`[daemons.postgres]`),
started by the main checkout only, on a `port` you must make unique per
project. Worktrees create their databases there; the database is named after
the branch (`feat/login` -> `feat_login`), and `postgres`, `template0` and
`template1` are refused.

- `mise daemons stop` in the main checkout also stops Postgres, hence every
  worktree's database. Start it again with `mise run db:start`.
- `mise daemons start apps` alone does not start Postgres — `wt setup` does.
  Never run `mise daemons start` without an argument in a worktree.
- `database ... does not exist` while Postgres starts is expected.

## Limits
- The namespace is unique per machine: a second clone of the same project, or
  an old directory still registered, conflicts (`pitchfork config list`).
- Code, ports and databases are isolated. **This is not a sandbox**: the agents
  share your account and the Postgres superuser.
- Redis, queues, file storage outside the repo: to be isolated separately.
- Ports are assigned among 511 slots: a rare collision is possible.
- Domains and database follow the current branch: do not switch branches in a
  configured checkout, the old route and database would stay in place.
- Beyond 63 characters a branch name is truncated: two branches sharing their
  first 63 characters collide, and the second one refuses to start.
- `wt rm` runs `mise daemons prune`, which also cleans up the state of other
  projects whose directory was deleted.
- pitchfork has its own proxy, but its names are
  `<daemon>.<worktree>.<project>`; routing goes through Caddy instead, which
  already owns 443. Do not enable the pitchfork proxy for this project.
