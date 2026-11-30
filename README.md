# wt — one worktree per agent

One git worktree per branch, each set up and torn down by your own commands,
so several agents work in parallel without colliding.

`wt` is a single bash script, at the root of the project it drives. It does the
git plumbing and nothing else: every project-specific action is a shell command
read from an environment variable. No state, no config file, no runtime beyond
git and bash.

## Commands

    wt clone <url> [dir]                bare repo in .bare + main checkout
    wt setup                            runs WT_SETUP in the current checkout
    wt create <branch> [--from <ref>]   new branch + worktree, then setup
    wt checkout <branch>                fetch an existing origin branch, then setup
    wt ls
    wt rm <branch> [--force]            runs WT_TEARDOWN, removes the worktree
    wt help

- `wt clone` replaces `git clone`: repository in `<dir>/.bare`, main checkout in
  `<dir>/<default branch>`, later worktrees in `<main checkout>.worktrees/`. It
  reads no variable, so any copy of the script can clone any repository.
- `wt create` refuses a branch that already exists, locally or on `origin`, and
  a `--from` ref that does not contain `wt`. Prints the directory to start your
  agent in.
- `wt checkout` is the other half: a branch that already exists on `origin`.
  Reuses the local branch if you already have one, otherwise creates it
  tracking `origin/<branch>`.
- `wt rm` **keeps the git branch**, refuses the main checkout and uncommitted
  changes (unless `--force`), and aborts if `WT_TEARDOWN` fails: the worktree
  stays, with its resources.
- `wt setup` again in each worktree after a machine restart, or a failed setup.

## The two hooks

Export them however your project loads its environment (mise, direnv, a `.env`
file, your shell). Each is a shell command, so `&&` and pipes are fine; a
missing one stops `wt`, which prints an example to copy.

    WT_SETUP="make worktree-setup"        # everything this worktree needs to
                                          # become usable, and whatever it
                                          # claims outside the repo. Its output
                                          # is all wt prints.
    WT_TEARDOWN="make worktree-teardown"  # undoes all of it (wt rm)

Two optional ones: `WT_EXEC`, a prefix that runs `wt` with a *target*
worktree's environment (`mise exec --`; empty means the environment follows the
directory, as with direnv); `WT_PRUNE`, cleanup run in the main checkout once
the worktree is gone, for what only makes sense then.

What those commands do, and what they isolate, is yours to decide — that is
where the real work lives. `examples/mise-caddy-postgres/` is one complete
answer: copy its files next to `wt` at your project root, and read its README.
