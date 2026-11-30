# generated from src/bashly.yml by scripts/completions.ts -- do not edit
complete -c wt -f
complete -c wt -n __fish_use_subcommand -a clone -d 'bare repo + main checkout'
complete -c wt -n __fish_use_subcommand -a create -d 'New branch, its worktree, and its setup'
complete -c wt -n __fish_use_subcommand -a checkout -d 'Existing branch on origin'
complete -c wt -n __fish_use_subcommand -a setup -d 'Start the current checkout'
complete -c wt -n __fish_use_subcommand -a rm -d 'Removes the worktree AND its resources'
complete -c wt -n __fish_use_subcommand -a ls -d 'List the worktrees'
complete -c wt -n '__fish_seen_subcommand_from clone' -l help -s h -d 'Show this help'
complete -c wt -n '__fish_seen_subcommand_from clone' -a "(__fish_complete_directories)"
complete -c wt -n '__fish_seen_subcommand_from create' -l from -x -d 'Reference to branch from' -a "(git branch --format='%(refname:short)') (git tag)"
complete -c wt -n '__fish_seen_subcommand_from create' -l help -s h -d 'Show this help'
complete -c wt -n '__fish_seen_subcommand_from checkout' -l help -s h -d 'Show this help'
complete -c wt -n '__fish_seen_subcommand_from checkout' -a "(git branch -r --format='%(refname:lstrip=3)' | grep -v '^HEAD\$')"
complete -c wt -n '__fish_seen_subcommand_from setup' -l help -s h -d 'Show this help'
complete -c wt -n '__fish_seen_subcommand_from rm' -l force -d 'Remove even with uncommitted changes'
complete -c wt -n '__fish_seen_subcommand_from rm' -l help -s h -d 'Show this help'
complete -c wt -n '__fish_seen_subcommand_from rm' -a "(git worktree list --porcelain | sed -n 's|^branch refs/heads/||p')"
complete -c wt -n '__fish_seen_subcommand_from ls' -l help -s h -d 'Show this help'
