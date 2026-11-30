die() { echo "error: $*" >&2; exit 1; }

# wt knows only these two hooks: the project says what they run.
# with no argument: both hooks, so a missing WT_HOOK_TEARDOWN is caught at setup
# time, not once the worktree has resources that can no longer be cleaned up
check_hooks() {
  local v missing="" vars=("$@")
  [ $# -gt 0 ] || vars=(WT_HOOK_SETUP WT_HOOK_TEARDOWN)
  for v in "${vars[@]}"; do
    [ -n "${!v:-}" ] || missing="$missing $v"
  done
  [ -z "$missing" ] && return 0
  die "undefined variable(s):$missing

Each hook is a shell command, exported by whatever loads this project's
environment (mise, direnv, a .env file...). Example, with mise:

  [env]
  WT_HOOK_SETUP = \"mise run app:setup\"        # everything this worktree needs
                                              # to answer: dependencies,
                                              # migrations, resources outside
                                              # the repo, processes, routes.
                                              # Prints its URLs.
  WT_HOOK_TEARDOWN = \"mise run app:teardown\"  # undoes all of it (wt rm)

Optional: WT_EXEC, a prefix that runs a command with a worktree's own
environment (\"mise trust --quiet && mise exec --\"); WT_HOOK_PRUNE, cleanup
run in the main checkout after a worktree is removed."
}

# a hook is a shell command, not a program: it may use &&, pipes, variables
run_hook() { sh -c "${!1}"; }

# runs a command with the environment of the current directory's worktree
exec_in() { sh -c "${WT_EXEC:-} \"\$@\"" sh "$@"; }

wt_path() {  # directory of the worktree holding branch $1
  git worktree list --porcelain | awk -v b="branch refs/heads/$1" \
    '/^worktree /{p=substr($0,10)} $0==b{print p}'
}

common_dir() { git rev-parse --path-format=absolute --git-common-dir; }

# where the worktrees live: next to .bare, flat. git worktree list is sorted by
# path, so it cannot tell us which checkout is which.
root_dir() { dirname "$(common_dir)"; }
new_dir() { echo "$(root_dir)/${1//\//-}"; }

# main checkout: the worktree on the repo's own HEAD, i.e. the default branch
main_dir() {
  local branch
  branch=$(git -C "$(common_dir)" symbolic-ref --quiet --short HEAD) || branch=""
  wt_path "$branch"
}

# sets a worktree up with ITS variables (wt comes from the PATH)
# bashly’s generated entry point is already called start()
start_worktree() {
  # the directory is named even when the setup fails: it exists, and the hook
  # can be retried in place with `wt setup`
  ( cd "$1" && exec_in wt setup ) || die "setup failed in $1 (fix it, then: wt setup)"
  echo "directory: $1"
}
