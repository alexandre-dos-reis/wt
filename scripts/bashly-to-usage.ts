#!/usr/bin/env bun
// src/bashly.yml -> dist/wt.usage -> dist/wt.{bash,fish,zsh}.
//
// dist/wt.usage is the interface file: a complgen grammar
// (https://github.com/adaszko/complgen), which is the half that knows about
// shells. complgen compiles it to a standalone completion script per shell --
// no completion engine at completion time, so a consumer installs wt and the
// file for their shell, nothing else. This script only translates; it writes
// no shell code of its own.
const source = "src/bashly.yml";
const grammarPath = "dist/wt.usage";
const shells = { bash: "--bash", fish: "--fish", zsh: "--zsh" };

type Node = Record<string, any>;

const quote = (s: string) => `"${s.replace(/["\\]/g, (c) => `\\${c}`)}"`;
// complgen names nonterminals in caps
const nonterminal = (...parts: string[]) => parts.join("-").toUpperCase().replace(/[^A-Z0-9-]/g, "-");

const rules = new Map<string, string>();

// what a bashly arg or flag value completes to, as a complgen expression
function candidates(node: Node, ...name: string[]): string {
  const block = node.completions ?? {};
  const values: string[] = [...(node.allowed ?? []), ...(block.static ?? [])];
  const options: string[] = block.options ?? [];
  const commands: string[] = block.dynamic ?? [];

  if (values.length && !commands.length) return `(${values.join(" | ")})`;
  // complgen knows these two itself
  if (options.includes("directories")) return "<DIRECTORY>";
  if (options.includes("files")) return "<PATH>";

  const id = nonterminal(...name);
  // several commands feed one nonterminal; `true` is the empty one, which
  // keeps the argument in the grammar without completing it
  rules.set(id, commands.length ? commands.join("; ") : "true");
  return `<${id}>`;
}

const bashly = Bun.YAML.parse(await Bun.file(source).text()) as Node;
const name: string = bashly.name;
const commands = (bashly.commands ?? []).filter((c: Node) => !c.private);

const alternatives = commands.map((command: Node) => {
  const parts = [command.name, quote(command.help ?? "")];
  for (const flag of (command.flags ?? []).filter((f: Node) => !f.private)) {
    const value = flag.arg ? ` ${candidates(flag, command.name, flag.arg)}` : "";
    parts.push(`[${flag.long} ${quote(flag.help ?? "")}${value}]`);
    if (flag.short) parts.push(`[${flag.short} ${quote(flag.help ?? "")}${value}]`);
  }
  // bashly gives every command its own -h
  parts.push(`[--help "Show this help"]`, `[-h "Show this help"]`);
  for (const arg of command.args ?? []) {
    const expression = candidates(arg, command.name, arg.name);
    parts.push(arg.required ? expression : `[${expression}]`);
  }
  return parts.join(" ");
});

const grammar = [
  `# generated from ${source} by scripts/bashly-to-usage.ts -- do not edit`,
  `${name} (${alternatives.join("\n   | ")}\n   );`,
  ...[...rules].map(([id, command]) => `<${id}> ::= {{{ ${command} }}};`),
].join("\n") + "\n";

await Bun.write(grammarPath, grammar);
console.log(`created ${grammarPath}`);

for (const [shell, flag] of Object.entries(shells)) {
  const target = `dist/${name}.${shell}`;
  const run = Bun.spawnSync(["complgen", flag, target, grammarPath]);
  const errors = run.stderr.toString();
  // complgen warns that zsh autoloads by file name; the README says to install
  // it as _wt, so that one is expected
  const unexpected = errors.includes("error") || (errors && shell !== "zsh");
  if (!run.success || unexpected) throw new Error(`complgen ${shell}: ${errors || "failed"}`);

  // self-check: a script that silently lost a command is worse than no script
  const body = await Bun.file(target).text();
  for (const command of commands) {
    if (!body.includes(command.name)) throw new Error(`${shell}: ${command.name} missing`);
    // bash has no way to display descriptions
    if (shell !== "bash" && !body.includes(command.help.split("\n")[0])) {
      throw new Error(`${shell}: no help for ${command.name}`);
    }
  }
  console.log(`created ${target}`);
}
