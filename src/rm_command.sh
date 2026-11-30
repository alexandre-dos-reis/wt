local branch=${args[branch]} dir main force=""
[ -z "${args[--force]:-}" ] || force=--force
main=$(main_dir)
dir=$(wt_path "$branch")
[ -n "$dir" ] || die "no worktree for $branch"
[ "$dir" != "$main" ] || die "refusing to remove the main checkout"
# check BEFORE destroying anything
[ -n "$force" ] || [ -z "$(git -C "$dir" status --porcelain)" ] \
  || die "uncommitted changes in $dir (--force to lose them)"
( cd "$dir" && exec_in wt remove-inside )
cd "$(root_dir)"
git worktree remove ${force:+"$force"} "$dir"
[ -z "${WT_PRUNE:-}" ] || run_hook WT_PRUNE || echo "to do by hand: $WT_PRUNE" >&2
