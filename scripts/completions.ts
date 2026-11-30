#!/usr/bin/env bun
// src/bashly.yml -> dist/wt.{bash,fish,zsh}: native completion scripts, with
// the command and flag help that bashly's own completions cannot carry, and
// nothing for the consumer to install but the file for their shell.
//
// shortcut: candidates are per command, not per argument position, which is
// enough for wt (no command has two different dynamic arguments). Positional
// tracking only becomes worth it if one does.
const source = "src/bashly.yml";

type Node = Record<string, any>;
type Candidates = { commands: string[]; values: string[]; directories: boolean; files: boolean };

const empty = (c: Candidates) => !c.commands.length && !c.values.length && !c.directories && !c.files;

function candidates(node: Node): Candidates {
  const block = node.completions ?? {};
  const options = block.options ?? [];
  return {
    commands: block.dynamic ?? [],
    values: [...(node.allowed ?? []), ...(block.static ?? [])],
    directories: options.includes("directories"),
    files: options.includes("files"),
  };
}

const spec = Bun.YAML.parse(await Bun.file(source).text()) as Node;
const name: string = spec.name;
const commands = (spec.commands ?? []).filter((c: Node) => !c.private).map((c: Node) => ({
  name: c.name as string,
  help: (c.help ?? "") as string,
  args: (c.args ?? []).map(candidates) as Candidates[],
  flags: [
    ...(c.flags ?? []).filter((f: Node) => !f.private).map((f: Node) => ({
      names: [f.long, f.short].filter(Boolean) as string[],
      long: f.long as string,
      help: (f.help ?? "") as string,
      arg: Boolean(f.arg),
      candidates: candidates(f),
    })),
    { names: ["--help", "-h"], long: "--help", help: "Show this help", arg: false, candidates: candidates({}) },
  ],
}));

// the union of a command's argument candidates (see the shortcut above)
function argCandidates(command: (typeof commands)[number]): Candidates {
  return {
    commands: command.args.flatMap((a) => a.commands),
    values: command.args.flatMap((a) => a.values),
    directories: command.args.some((a) => a.directories),
    files: command.args.some((a) => a.files),
  };
}

const header = `# generated from ${source} by scripts/completions.ts -- do not edit`;

// --- fish: descriptions and command substitution are native --------------
function fish(): string {
  const sq = (s: string) => `'${s.replace(/\\/g, "\\\\").replace(/'/g, "\\'")}'`;
  // the substitutions land inside fish double quotes, which eat $ and \
  const dq = (s: string) => s.replace(/[\\$"]/g, (c) => `\\${c}`);
  const subst = (c: Candidates) => {
    const parts = [...c.commands, ...(c.directories ? ["__fish_complete_directories"] : [])];
    const values = c.values.length ? [`printf '%s\\n' ${c.values.join(" ")}`] : [];
    return [...values, ...parts].map((p) => `(${dq(p)})`).join(" ");
  };
  const lines = [header, `complete -c ${name} -f`];
  for (const c of commands) {
    lines.push(`complete -c ${name} -n __fish_use_subcommand -a ${c.name} -d ${sq(c.help)}`);
  }
  for (const c of commands) {
    const seen = `-n '__fish_seen_subcommand_from ${c.name}'`;
    for (const f of c.flags) {
      const short = f.names.find((n) => n.length === 2 && !n.startsWith("--"));
      const flag = [`complete -c ${name}`, seen, `-l ${f.long.replace(/^--/, "")}`];
      if (short) flag.push(`-s ${short.slice(1)}`);
      if (f.arg) flag.push("-x"); // takes a value, and never a file name
      flag.push(`-d ${sq(f.help)}`);
      // one line, as fish's own completions do: the values inherit the help
      if (!empty(f.candidates)) flag.push(`-a "${subst(f.candidates)}"`);
      lines.push(flag.join(" "));
    }
    const args = argCandidates(c);
    if (!empty(args)) {
      lines.push(`complete -c ${name} ${seen} ${args.files ? "-F" : `-a "${subst(args)}"`}`);
    }
  }
  return lines.join("\n") + "\n";
}

// --- bash: compgen, no descriptions (bash cannot show them) --------------
function bash(): string {
  const words = (c: Candidates) => [...c.values, ...c.commands.map((cmd) => `$(${cmd})`)].join(" ");
  const lines = [header, `_${name}_completions() {`,
    `  local current=\${COMP_WORDS[COMP_CWORD]} previous=\${COMP_WORDS[COMP_CWORD-1]}`,
    `  local command=\${COMP_WORDS[1]:-}`,
    `  if ((COMP_CWORD == 1)); then`,
    `    mapfile -t COMPREPLY < <(compgen -W ${JSON.stringify(commands.map((c) => c.name).join(" "))} -- "$current")`,
    `    return`,
    `  fi`,
    `  case $command in`];
  for (const c of commands) {
    lines.push(`    ${c.name})`,
      `      if [[ $current == -* ]]; then`,
      `        mapfile -t COMPREPLY < <(compgen -W ${JSON.stringify(c.flags.flatMap((f) => f.names).join(" "))} -- "$current")`,
      `        return`,
      `      fi`);
    for (const f of c.flags.filter((f) => f.arg && !empty(f.candidates))) {
      lines.push(`      if [[ $previous == ${f.names.join(" || $previous == ")} ]]; then`,
        `        mapfile -t COMPREPLY < <(compgen -W "${words(f.candidates)}" -- "$current")`,
        `        return`,
        `      fi`);
    }
    const args = argCandidates(c);
    if (args.directories) lines.push(`      mapfile -t COMPREPLY < <(compgen -d -- "$current")`);
    else if (args.files) lines.push(`      mapfile -t COMPREPLY < <(compgen -f -- "$current")`);
    else if (!empty(args)) lines.push(`      mapfile -t COMPREPLY < <(compgen -W "${words(args)}" -- "$current")`);
    lines.push(`      ;;`);
  }
  lines.push(`  esac`, `}`, `complete -F _${name}_completions ${name}`);
  return lines.join("\n") + "\n";
}

// --- zsh: _describe carries the descriptions -----------------------------
function zsh(): string {
  const sq = (s: string) => `'${s.replace(/'/g, "'\\''")}'`;
  const described = (pairs: [string, string][]) => pairs.map(([v, d]) => sq(`${v}:${d.replace(/:/g, "\\:")}`)).join(" ");
  const add = (c: Candidates, indent: string) => {
    const lines: string[] = [];
    if (c.values.length) lines.push(`${indent}compadd -- ${c.values.map(sq).join(" ")}`);
    for (const cmd of c.commands) lines.push(`${indent}compadd -- \${(f)"$(${cmd})"}`);
    if (c.directories) lines.push(`${indent}_directories`);
    if (c.files) lines.push(`${indent}_files`);
    return lines;
  };
  const lines = [`#compdef ${name}`, header, ``, `_${name}_completions() {`,
    `  local -a commands=(${described(commands.map((c) => [c.name, c.help] as [string, string]))})`,
    `  if ((CURRENT == 2)); then`,
    `    _describe -t commands '${name} command' commands`,
    `    return`,
    `  fi`,
    `  local current=$words[CURRENT] previous=$words[CURRENT-1]`,
    `  case $words[2] in`];
  for (const c of commands) {
    lines.push(`    ${c.name})`,
      `      if [[ $current == -* ]]; then`,
      `        local -a flags=(${described(c.flags.flatMap((f) => f.names.map((n) => [n, f.help] as [string, string])))})`,
      `        _describe -t flags flag flags`,
      `        return`,
      `      fi`);
    for (const f of c.flags.filter((f) => f.arg && !empty(f.candidates))) {
      lines.push(`      if [[ $previous == (${f.names.join("|")}) ]]; then`, ...add(f.candidates, "        "), `        return`, `      fi`);
    }
    lines.push(...add(argCandidates(c), "      "), `      ;;`);
  }
  lines.push(`  esac`, `}`, ``, `_${name}_completions "$@"`);
  return lines.join("\n") + "\n";
}

// self-check: a script that silently lost a command is worse than no script
const outputs: Record<string, string> = { fish: fish(), bash: bash(), zsh: zsh() };
for (const [shell, body] of Object.entries(outputs)) {
  for (const c of commands) {
    if (!body.includes(c.name)) throw new Error(`${shell}: ${c.name} missing`);
    // bash cannot display help, and zsh escapes the colons in it
    const fragment = c.help.split(/[:\n]/)[0];
    if (shell !== "bash" && !body.includes(fragment)) throw new Error(`${shell}: no help for ${c.name}`);
  }
}
for (const [shell, body] of Object.entries(outputs)) {
  await Bun.write(`dist/${name}.${shell}`, body);
  console.log(`created dist/${name}.${shell}`);
}
