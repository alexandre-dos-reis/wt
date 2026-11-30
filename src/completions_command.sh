# generated next to this script, by scripts/completions.ts
# shortcut: readlink -f is GNU coreutils, upgrade when wt has to run on macOS
local file
file="$(dirname "$(readlink -f "$0")")/$(basename "$0").${args[shell]}"
[ -f "$file" ] || die "not found: $file (mise run build generates it)"
cat "$file"
