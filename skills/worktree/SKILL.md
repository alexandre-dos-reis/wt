---
name: worktree
description: Give a branch or PR its own git worktree served at its own HTTPS hostname, so several agents can work on several PRs at once without fighting over ports. Use when asked to work on a PR, preview a branch in a browser, run two branches side by side, or when a branch URL returns 503.
---

# Per-branch worktrees on local HTTPS

Each branch gets a worktree, a slot of ports, and a URL like
`https://<slug>.<service>.<project>.dev`. Adding a branch changes no
configuration and reloads nothing: the checkout's own proxy binds a unix socket
named after the branch, and the host-wide edge dials the socket the hostname
names.

## Working on a PR

```
wt up 1234          # or: wt up feat/some-branch
cd .worktrees/<slug>
wt dev <slug>       # long-running; the URL is printed
```

`wt up` prints the URLs. `wt list` shows what exists and whether each socket is
live. When finished: `wt down 1234`.

`wt dev` does not return — it is the dev server. Run it in its own terminal or
in the background, never as a step you wait on.

## Rules

- **One worktree per branch, and never edit another branch's worktree.** The
  whole point is that two agents do not share a tree. `git -C` or `cd` into your
  own `.worktrees/<slug>` and stay there.
- **Do not hardcode a port or a hostname.** Both come from `.wt/env.sh`, which
  `wt` generates per checkout. Read `$DOMAIN`, `$PORT`, `$<SERVICE>_URL` from
  the environment. A port written into a config file will be wrong in every
  other worktree.
- **Do not edit `.wt/`, `.wt/env.sh`, or `~/.config/caddy/conf.d/`.** They are
  generated. Change `.wt.sh` instead, which is the project's own config.
- **Shared services are shared.** One postgres, one object store; a branch gets
  its own database name or key prefix through `WT_NAMESPACED`. Do not start a
  second postgres for a branch.

## When a branch URL does not work

Run `wt doctor` first — it checks the five things that fail as an opaque browser
error rather than as an error from the tool, and prints the fix for each.

| symptom | cause |
|---|---|
| `503 No worktree is serving …` | nothing is listening on that branch's socket: `wt dev <slug>` |
| `503 The main checkout is not running` | same, for the unprefixed hostname |
| browser warns about the certificate | the edge CA is not trusted: `caddy trust` |
| name does not resolve at all | no wildcard DNS for the domain: see `nixos/wt-dns.nix` |
| vite says "Blocked request" | `allowedHosts` is not reading `$DOMAIN` |

A third-party OAuth callback or webhook cannot reach a branch hostname, because
the provider only accepts registered redirect URLs. That needs a tunnel, not a
change here.
