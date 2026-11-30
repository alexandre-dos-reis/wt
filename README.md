# One worktree per agent: https://<branch>.<app>.my-project

    browser -> dnsmasq (*.my-project = 127.0.0.1)
            -> Caddy :443 (internal TLS) -> 127.0.0.1:<worktree port>
    mise + pitchfork: each worktree's daemons
    1 Postgres instance per project: 1 database per worktree

pitchfork has its own proxy, but its names are `<daemon>.<worktree>.<project>`
(with no worktree part on the main checkout). To get `<branch>.<app>`, and
since Caddy already owns 443, routing goes through Caddy. Do not enable the
pitchfork proxy for this project.

## 1. Once per machine

Requirements: a recent mise (tested: 2026.11.14), the `caddy` command, git,
curl. mise daemons are **experimental**.

### ~/.config/mise/config.toml (merge with what you have)

    [env]   # only if the defaults in mise.toml do not suit you
    CADDYFILE = "/etc/caddy/Caddyfile"             # your Caddyfile
    CADDY_ADMIN = "unix//run/caddy/admin.sock"     # your socket
    CADDY_SITES_DIR = "/etc/caddy/sites"           # writable by you

On macOS (Homebrew), the Caddyfile usually is `$(brew --prefix)/etc/Caddyfile`.

### Caddy
Add this at the end of the Caddyfile (same directory as CADDY_SITES_DIR):

    import /etc/caddy/sites/*.caddy

Create that directory: it must be writable by you and readable by Caddy
(otherwise the routes vanish when the service restarts).
Your user must be able to write to the admin socket, for example with
`admin "unix//run/caddy/admin.sock|0220"` and the right group. That access
grants full control over Caddy.

**Careful**: the script runs `caddy reload` from the Caddyfile. That replaces
the whole active config. If you add routes through the JSON API (or start Caddy
with `--resume`), do not use this kit as is.
If your Caddyfile uses `{$VARIABLES}`, they must exist in your shell.

Trust the local authority:

    caddy trust --address unix//run/caddy/admin.sock

The applications call each other over HTTPS. For Node, add
`NODE_EXTRA_CA_CERTS` under `[env]` in the same global config, with the
absolute path of Caddy's `root.crt` (readable by you). The demo needs it.

### DNS (/etc/hosts has no wildcards)
`my-project` is used here as a local suffix: it is not a name reserved for that
purpose. In the browser, type the address with `https://`, otherwise it may be
taken for a search. The browser's secure DNS (DoH) can bypass local resolution.

macOS:

    brew install dnsmasq
    printf 'address=/my-project/127.0.0.1\nlocal=/my-project/\n' >> "$(brew --prefix)/etc/dnsmasq.conf"
    sudo brew services start dnsmasq
    sudo mkdir -p /etc/resolver
    echo 'nameserver 127.0.0.1' | sudo tee /etc/resolver/my-project

Linux with systemd-resolved: in the dnsmasq config

    port=5354
    listen-address=127.0.0.1
    bind-interfaces
    address=/my-project/127.0.0.1
    local=/my-project/

then in `/etc/systemd/resolved.conf.d/my-project.conf`:

    [Resolve]
    DNS=127.0.0.1:5354
    Domains=~my-project

and restart dnsmasq, then systemd-resolved.

## 2. In the project

Copy `mise.toml`, `bin/`, `AGENTS.md` and the `.gitignore` line to the root of
your project (plus `dev/` for the demo). Merge with the existing files.

**All the configuration is in `mise.toml`**; `bin/wt` holds only the logic.
What to adapt: `project` and `namespace` (same value), the domains, the
daemons, `caddy:routes`, `app:setup` and `app:teardown`.

`bin/wt` writes no name of your project: the four hooks it calls are named by
variables in `mise.toml`, which you can point at your own tasks.

| variable | value here | role |
| --- | --- | --- |
| `WT_SETUP` | `app:setup` | prepares this worktree: dependencies, migrations, resources outside the repo (here `db:create`) |
| `WT_TEARDOWN` | `app:teardown` | destroys what `WT_SETUP` created (here `db:drop`); called by `wt rm` |
| `WT_ROUTES` | `caddy:routes` | this worktree's Caddy blocks; `wt setup` extracts the URLs it prints from them |
| `WT_DAEMONS` | `apps` | daemon group each worktree starts (without Postgres) |

A missing variable stops `wt`, which prints the missing names and the `[env]`
block to copy. A project with no database therefore keeps `bin/wt` as is: it
drops `[daemons.postgres]`, the `db:*` tasks and the matching `depends`.

To add an application: its `_DOMAIN` / `_URL`, its daemon, its block in
`caddy:routes`, and a `-u NAME_PORT` in every application's command.

**Commit before creating worktrees**, then:

    mise trust
    wt setup                                     # main checkout
    wt create feat/login                         # new branch from HEAD
    wt create fix/bug --from origin/main         # from a branch, a tag or a commit
    wt ls
    wt rm feat/login                             # runs app:teardown; keeps the git branch

### Bare clone (optional)
For a new clone, `wt clone` puts the repository in `.bare` and the main
checkout in a subdirectory, instead of a regular clone:

    path/to/bin/wt clone <repo url> [dir]   # outside any repository
    cd <dir>/<default branch>
    mise trust && mise exec -- wt setup

`wt clone` reads no project configuration: any copy of `bin/wt` can clone any
repository, whether it uses this kit or not. So you can keep a copy outside any
project (`~/.local/bin/wt`, for instance) and use only `wt clone`; the other
commands do need `mise.toml` and run inside the project.

The directory must be empty or must not exist. The `remote.origin.fetch`
refspec is set so that `git fetch` sees every branch on the server. Worktrees
created afterwards by `wt create` go, as with a regular clone, into
`<main checkout>.worktrees/`.

mise adds `bin/` to the project's `PATH`: `wt` is available if mise is active
in your shell (`mise activate`). Otherwise: `mise exec -- wt ...`.

`wt create` refuses a branch that already exists (locally or on `origin`, as of
the last `git fetch`). The `--from` reference must contain `bin/wt`; it is not
tracked as upstream. To work with an agent, start it in the directory printed
by `wt create`.

To reopen a branch kept after `wt rm`, from the main checkout:

    git worktree add ../<project>.worktrees/<dir> <branch>
    cd ../<project>.worktrees/<dir>
    mise trust
    mise exec -- wt setup

After a machine restart: `wt setup` in each worktree.

Every project has **its own Postgres instance**, declared in its `mise.toml`
(`[daemons.postgres]`). Only the main checkout starts it; its data belongs to
it. The worktrees create their databases there. Give each project a different
`port`. `mise daemons stop` in the main checkout also stops Postgres, hence
access to every worktree's database. To start it again: `mise run db:start`.
`mise daemons start apps` alone does not start Postgres: `wt setup` does. A
`database ... does not exist` message may show up while Postgres starts, before
the database is created. Do not use `mise daemons start` without an argument in
a worktree: run `mise daemons start apps`.

The database is named after the branch: `feat/login` gives `feat_login`. Beyond
63 characters the name is truncated with a hash. The branches `postgres`,
`template0` and `template1` are refused.

## 3. On the application side
- Listen on 127.0.0.1, port `PORT`. No application receives another's port: to
  reach them, use `FRONT_URL` / `API_URL` (with Vite, expose them under a
  `VITE_...` name).
- Vite proxy to the API: `target: process.env.API_URL`, `changeOrigin: true`.
- Database: `$DATABASE_URL`.
- CORS: allow exactly `$FRONT_URL`.
- Cookies: no `Domain=.my-project`, otherwise they are shared across branches.
- Vite: `server.allowedHosts: ['.my-project']`. If HMR fails:
  `server.hmr: { protocol: 'wss', clientPort: 443 }`.
- `.env` and other git-ignored files are not copied into the worktrees.

Port separation applies to the daemons' environment. mise tasks and an agent's
shell always see every variable.

## Limits
- The namespace is unique per machine: a second clone of the same project, or an
  old directory still registered, conflicts (`pitchfork config list`).
- Code, ports and databases are isolated. **This is not a sandbox**: the agents
  share your account and the Postgres superuser.
- Redis, queues, file storage outside the repo: to be isolated separately.
- Ports are assigned among 511 slots: a rare collision is possible.
- Domains and database follow the current branch: do not switch branches in a
  configured checkout. The old route and the old database would stay in place.
- `wt rm` runs `mise daemons prune`, which also cleans up the state of other
  projects whose directory was deleted.
