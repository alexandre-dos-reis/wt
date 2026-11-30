check_hooks
# the hooks run at the root, even when wt is called from a subdirectory
cd "$(git rev-parse --show-toplevel)"
git symbolic-ref --quiet HEAD >/dev/null || die "detached HEAD"
run_hook WT_HOOK_SETUP
