# runs inside the worktree being removed, hence with ITS variables
check_hooks WT_HOOK_TEARDOWN   # WT_HOOK_SETUP is useless here: never block a cleanup
# a failure aborts wt rm: the worktree stays, with its resources
run_hook WT_HOOK_TEARDOWN
