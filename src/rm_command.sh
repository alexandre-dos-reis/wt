local branch=${args[branch]} dir main force=""
[ -z "${args[--force]:-}" ] || force=--force
main=$(main_dir)
dir=$(wt_path "$branch")
[ -n "$dir" ] || die "no worktree for $branch"
[ "$dir" != "$main" ] || die "refusing to remove the main checkout"
# your shell would be left in a deleted directory
case $PWD/ in "$dir"/*) die "you are inside $dir (cd out of it first)";; esac
# check BEFORE destroying anything
[ -n "$force" ] || [ -z "$(git -C "$dir" status --porcelain)" ] \
  || die "uncommitted changes in $dir (--force to lose them)"
cd "$(root_dir)"
git worktree remove ${force:+"$force"} "$dir"
