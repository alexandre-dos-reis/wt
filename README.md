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
Run in a checkout: runs `WT_SETUP`, which is what makes the worktree answer
and prints its URLs. Run it in the main checkout first, in each worktree after
a machine restart, and again after a failed setup. Works from a subdirectory
(the hook always runs at the repo root); refuses a detached HEAD.

### wt create <branch> [--from <ref>]
Creates the branch (default from `HEAD`), its worktree in
`<main checkout>.worktrees/<branch>`, and runs `wt setup` there. Prints the
directory to start your agent in.

Refuses a branch that already exists, locally or on `origin` as of the last
`git fetch`. `--from` must point at a ref containing `bin/wt`; it is not
tracked as upstream.

### wt rm <branch> [--force]
Runs `WT_TEARDOWN` (which stops the processes and drops the database), removes
the worktree, then `WT_PRUNE` (which frees the ports and drops the route). A
failing `WT_TEARDOWN` aborts the removal: the worktree stays, with its
resources; a failing `WT_PRUNE` only prints the command to run by hand, the
worktree is already gone. **Keeps the git branch.** Refuses the main checkout,
and refuses to run with uncommitted changes, unless `--force`. To reopen the branch later:

    git worktree add ../<project>.worktrees/<dir> <branch>
    cd ../<project>.worktrees/<dir>
    mise trust
    mise exec -- wt setup

## Install, once per machine

Requirements: a recent mise (tested: 2026.11.14), `caddy`, git, curl. mise
daemons are **experimental**.

Nothing to add to the Caddyfile: `caddy:reload` rebuilds the whole config
from the worktrees and pushes it on standard input, starting with an
`import` of your Caddyfile so your machine's global options survive.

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

- On macOS (Homebrew) the Caddyfile usually is `$(brew --prefix)/etc/Caddyfile`.
- `caddy:reload` **replaces the whole active config** with your Caddyfile plus
  this project's worktrees. Routes added through the JSON API, another project
  driving Caddy the same way, or `--resume`: not compatible as is.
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
namespace), `domain` (the URL suffix), the daemons,
`app:setup` and `app:teardown`. To add an application: its `_DOMAIN` / `_URL`, its daemon,
its block in `caddy:routes`, and a `-u NAME_PORT` in every application's
command.

`bin/wt` mentions neither your project nor mise: every project-specific action
is a **shell command** read from an environment variable. Here they are mise
tasks, but `make`, `npm run`, `docker compose` or a script of your own work the
same. A missing one stops `wt`, which prints the `[env]` block to copy.

| variable | value here | role |
| --- | --- | --- |
| `WT_SETUP` | `mise run app:setup` | everything that makes this worktree answer: dependencies, migrations, resources outside the repo (here `db:create`), processes, routes. Ends by printing its URLs, which is all `wt setup` and `wt create` show |
| `WT_TEARDOWN` | `mise run app:teardown` | undoes all of it (here `daemons stop` then `db:drop`); called by `wt rm` |

Two optional variables:

| variable | value here | role |
| --- | --- | --- |
| `WT_EXEC` | `mise trust --quiet && mise exec --` | prefix that runs `bin/wt` with a *target* worktree's environment (`wt create`, `wt rm`). Empty: `wt` is run as is, which assumes the environment follows the directory (direnv, a shell hook) |
| `WT_PRUNE` | `mise --yes daemons prune; mise run caddy:reload` | runs in the main checkout **after** the worktree is gone: frees its ports and drops its route |

Two hooks, because `wt` has exactly two moments: a worktree starts existing, a
worktree stops existing. It never ran "prepare" without "start", nor "stop"
without "destroy", so splitting them only moved your `&&` into `wt`. Sequence,
ordering and error tolerance are the project's business — here `app:teardown`
keeps going when `daemons stop` fails, because nothing may ever have started.

`bin/wt` writes nothing of its own either — no config file, no state file, no
lock — and reads no project variable: `APP_BRANCH`, `DATABASE_URL` and the rest
exist for your applications and your hooks, not for `wt`.

### Routes without a file

`caddy:routes` prints one worktree's blocks; `caddy:reload` concatenates them
**for every worktree of the repo** (`git worktree list` + `mise -C <dir> run
caddy:routes`, so each one supplies its own domains and ports) and pipes the
result to `caddy reload --config /dev/stdin`. Caddy's config is therefore
always rebuilt from the environment, never from files `wt` would have to write,
include, and clean up.

Two consequences:

- Every worktree of the repo is in the config, running or not: mise derives
  the ports from the namespace, so a worktree whose daemons are stopped keeps
  its route and its port, and answers again as soon as they start — no reload
  needed after a machine restart. A worktree created without `wt` therefore
  gets a route that answers 502 until you run `wt setup` in it. A worktree
  whose config cannot be read at all is skipped with a message, not fatal.
- Removing a worktree needs no bookkeeping: the next reload (from `WT_PRUNE`)
  no longer sees it.

nginx, Traefik or an `ssh` tunnel replaces `caddy:routes` + `caddy:reload`
alone; `bin/wt` is unaffected.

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
- Two branches whose slug collides (truncation past 63 characters, or a
  difference `slugify` erases) share a domain and a database. `wt` no longer
  reserves the name — there is no file left to reserve it with — so the guards
  are elsewhere: `caddy:reload` refuses a config with two identical site
  addresses, so the second `wt setup` fails loudly, and `db:drop` refuses to
  drop a database another worktree still resolves to.
- `wt rm` runs `WT_PRUNE` (`mise daemons prune`), which also cleans up the
  state of other projects whose directory was deleted.
- pitchfork has its own proxy, but its names are
  `<daemon>.<worktree>.<project>`; routing goes through Caddy instead, which
  already owns 443. Do not enable the pitchfork proxy for this project.
