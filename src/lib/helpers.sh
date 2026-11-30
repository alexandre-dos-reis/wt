die() { echo "error: $*" >&2; exit 1; }

# Every hook is optional: a project may use wt as plain git plumbing, and a
# setup with nothing to undo needs no teardown. wt says what it skipped rather
# than refusing. The contract is documented in the README, not in an error.
#
# A hook is a shell command, not a program: it may use &&, pipes, variables.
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
