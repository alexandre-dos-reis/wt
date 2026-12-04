# wt — opinionated git worktrees

`git worktree` leaves every choice to you: where each worktree goes, what it
is called, which branch it starts from, what happens to it when you are done.
`wt` makes those choices once, the same way every time, so you (or several
agents in parallel) never have to think about them.

    my-project/
    ├── .bare/          the repository (wt clone)
    ├── main/           the main checkout, on the default branch
    ├── feat-login/     feat/login
    └── fix-42/         fix-42

## The opinions

- **One branch, one directory, one name.** Every worktree sits next to the
  main checkout, named after its branch (`/` becomes `-`). You always know
  where a branch lives: `cd ../feat-login`.
- **The repository is bare.** No checkout is special enough to hold `.git`:
  `main/` is a worktree like the others.
- **Your local branch wins.** `wt checkout` takes it as is, even ahead of
  `origin`, without fetching. Only a branch you do not have yet is fetched,
  and then tracks `origin/<branch>`.
- **Creating means new.** `wt checkout -b` refuses a branch that already
  exists, locally *or on origin*: forking someone else's branch name by typo
  is worse than stopping.
- **Repeating is safe.** `wt checkout` on a branch that already has its
  worktree only prints that directory.
- **The worktree you are in is never touched.** `wt checkout` creates or finds
  another directory; it never switches the branch under your feet. Inside a
  worktree, change worktree (`wt checkout`), not branch (`git checkout`).
- **Removing is careful.** `wt rm` keeps the git branch, and refuses the main
  checkout, the worktree your shell is in, and uncommitted changes (unless
  `--force`).
- **Nothing else.** No state, no config file, no hooks, no runtime beyond git
  and bash. Setting a worktree up is your project's job (see below).

## Commands

    wt clone <url> [dir]                    bare repo in .bare + main checkout
    wt checkout <branch>                    its worktree
    wt checkout -b <branch> [--from <ref>]  new branch (from HEAD) + worktree
    wt ls                                   the worktrees
    wt rm <branch> [--force]                removes the worktree, keeps the branch
    wt --help

`clone` and `checkout` print the directory, alone, on standard output; git's
output and a `next: cd <dir>` hint go to standard error. A script cannot move
its shell, so the `cd` is yours to type, or to compose:

    cd "$(wt checkout -b feat/x)"

## Install

`dist/wt` is a single bash script: put it on your PATH.

### Completions

One standalone script per shell, with the help text of every command and flag.
They need nothing but your shell:

```fish
# fish: autoloaded by filename
cp dist/wt.fish ~/.config/fish/completions/wt.fish
```

```bash
# bash: needs the bash-completion package, which loads by command name
mkdir -p ~/.local/share/bash-completion/completions
cp dist/wt.bash ~/.local/share/bash-completion/completions/wt
```

```zsh
# zsh: the file must be named _wt, in a directory on $fpath before compinit
mkdir -p ~/.zsh/completions
cp dist/wt.zsh ~/.zsh/completions/_wt
# then, in ~/.zshrc above compinit:  fpath=(~/.zsh/completions $fpath)
```

Nothing happens in zsh? `rm -f ~/.zcompdump*` and restart the shell. If you
package wt, do the same drop in the build: `installShellCompletion --cmd wt
--fish dist/wt.fish` on Nix.

Candidates are read from git when you press Tab: `wt checkout <Tab>` lists
local and origin branches, `wt rm <Tab>` only branches that have a worktree,
`wt checkout --from <Tab>` branches and tags. bash shows them without
descriptions: it has no way to display them.

## Setting a worktree up

Not `wt`'s job. Dependencies, databases, ports, routes: your project runs its
own commands after `wt checkout` and before `wt rm`, from a Makefile, a
script, or a task runner:

    dir=$(wt checkout -b feat/x) && (cd "$dir" && make setup)
    (cd "$(wt checkout feat/x)" && make teardown) && wt rm feat/x

Run the teardown before `wt rm`: once the worktree is gone, so is what told
you which resources were its own. And check for uncommitted changes yourself
first, or the teardown runs and `wt rm` then refuses.

`examples/mise-caddy-postgres/` is one complete answer, as mise tasks: copy
its files to your project root, and read its README.

## Building

`dist/` is generated from `src/` by `mise run build`: [bashly](https://bashly.dev)
writes `dist/wt`, `scripts/bashly-to-usage.ts` translates `src/bashly.yml` into
the [complgen](https://github.com/adaszko/complgen) grammar `dist/wt.usage`,
and complgen compiles it into `dist/wt.{bash,fish,zsh}`.
