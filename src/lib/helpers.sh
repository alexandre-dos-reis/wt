die() { echo "error: $*" >&2; exit 1; }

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
