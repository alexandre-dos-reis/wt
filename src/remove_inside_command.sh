# runs inside the worktree being removed, hence with ITS variables
[ -n "${WT_HOOK_TEARDOWN:-}" ] || exit 0
# a failure aborts wt rm: the worktree stays, with its resources
run_hook WT_HOOK_TEARDOWN
