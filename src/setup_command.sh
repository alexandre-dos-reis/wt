# the hooks run at the root, even when wt is called from a subdirectory
cd "$(git rev-parse --show-toplevel)"
git symbolic-ref --quiet HEAD >/dev/null || die "detached HEAD"
[ -n "${WT_HOOK_SETUP:-}" ] || { echo "no WT_HOOK_SETUP: nothing to set up" >&2; exit 0; }
run_hook WT_HOOK_SETUP
