#!/usr/bin/env bun
// src/bashly.yml -> a carapace spec (dist/wt.yaml) -> carapace emits the
// completion script of each shell (dist/wt.<shell>), which `wt completions`
// prints. bashly's own completions carry no help text; carapace's spec has a
// description per command and flag. Candidates stay declared in bashly.yml, so
// there is still one source of truth.
//
// Note: the scripts carapace emits call carapace at completion time, so it has
// to be installed on the consumer's machine too.
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const source = "src/bashly.yml";
const shells = ["bash", "fish", "zsh"];

type Node = Record<string, any>;

// a bashly `completions:` block -> carapace candidates
function candidates(node: Node): string[] {
  const block = node.completions ?? {};
  const values: string[] = [...(node.allowed ?? []), ...(block.static ?? [])];
  // carapace runs these through sh, one candidate per line, like bashly did
  values.push(...(block.dynamic ?? []).map((command: string) => `$(${command})`));
  for (const option of block.options ?? []) {
    if (option === "files") values.push("$files");
    if (option === "directories") values.push("$directories");
    // no-space: carapace decides spacing itself
  }
  return values;
}

function flagKey(flag: Node): string {
  const names = flag.short ? `${flag.short}, ${flag.long}` : flag.long;
  return flag.arg ? `${names}=` : names;
}

function command(bashly: Node, root = false): Node {
  // carapace shows the description on one line: its first sentence
  const help: string = bashly.help ?? "";
  const spec: Node = {
    name: bashly.name,
    description: help.match(/^.*?\.(?=\s|$)/)?.[0] ?? help.split("\n")[0],
  };
  if (bashly.alias) spec.aliases = [bashly.alias].flat();

  // bashly gives every command -h, carapace inherits it from the root
  if (root) {
    spec.flags = { "-v, --version": "Show version number" };
    spec.persistentflags = { "-h, --help": "Show this help" };
  }

  const flags: Node = {};
  const flagCompletion: Node = {};
  for (const flag of (bashly.flags ?? []).filter((f: Node) => !f.private)) {
    flags[flagKey(flag)] = flag.help;
    const values = candidates(flag);
    if (values.length) flagCompletion[flag.long.replace(/^--/, "")] = values;
  }
  if (Object.keys(flags).length) spec.flags = { ...spec.flags, ...flags };

  const positional = (bashly.args ?? []).map(candidates);
  while (positional.length && !positional.at(-1)!.length) positional.pop();

  const completion: Node = {};
  if (Object.keys(flagCompletion).length) completion.flag = flagCompletion;
  if (positional.length) completion.positional = positional;
  if (Object.keys(completion).length) spec.completion = completion;

  const children = (bashly.commands ?? []).filter((c: Node) => !c.private);
  if (children.length) spec.commands = children.map((c: Node) => command(c));

  return spec;
}

const bashly = Bun.YAML.parse(await Bun.file(source).text()) as Node;
const name: string = bashly.name;
const spec = command(bashly, true);

// self-check: a spec that silently lost a command is worse than no spec
const expected = (bashly.commands ?? []).filter((c: Node) => !c.private).length;
if ((spec.commands?.length ?? 0) !== expected) {
  throw new Error(`${expected} public commands, ${spec.commands?.length ?? 0} in the spec`);
}
for (const c of spec.commands ?? []) {
  if (!c.description) throw new Error(`no description for ${c.name}`);
}

const yaml = Bun.YAML.stringify(spec, null, 2);
await Bun.write(`dist/${name}.yaml`, yaml);
console.log(`created dist/${name}.yaml`);

// carapace emits per-shell scripts for a spec it has loaded, and it loads
// specs from its config directory only
const root = mkdtempSync(join(tmpdir(), "wt-carapace-"));
await Bun.write(join(root, "carapace", "specs", `${name}.yaml`), yaml);

for (const shell of shells) {
  const run = Bun.spawnSync(["carapace", name, shell], {
    env: { ...process.env, XDG_CONFIG_HOME: root },
  });
  const script = run.stdout.toString();
  if (!run.success || !script.includes(name)) {
    throw new Error(`carapace ${name} ${shell} failed: ${run.stderr.toString() || "empty output"}`);
  }
  await Bun.write(`dist/${name}.${shell}`, script);
  console.log(`created dist/${name}.${shell}`);
}
