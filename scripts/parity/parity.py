#!/usr/bin/env python3
"""Compare what this flake builds and exports between two revisions.

    parity.py compare BASE HEAD [--expected expected.toml] [--output report.md]
    parity.py snapshot REF -o snapshot.json

BASE and HEAD are git revisions, snapshot files, or "." for the working tree
(untracked files included; it is stored as a commit no branch points to).

Every change to this repository changes every host's drvPath, because hosts
refer to the flake's own source. So derivations are compared by a canonical
hash in which references to that source are replaced by the referenced path and
its content. When two canonical hashes differ, the report shows the derivations
that caused it, not everything that depends on them.

Compared are derivations, option names, module arguments, and state versions.
The values of options count only as far as they end up in a derivation.

A path to the source as a whole becomes a bare <self>: a derivation that reads
the entire source is not reported when only the source changed. A symbolic link
in the source counts by where it points, not by what is there.

Exit status: 0 when every difference is expected. 1 when one is not, or when an
expected-difference rule or a known failure is out of date. 2 when the comparison
could not run, or something that is no known failure fails on both sides.
"""

import argparse
import ast
import collections
import concurrent.futures
import difflib
import fnmatch
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import tomllib
import traceback

INVENTORY = pathlib.Path(__file__).with_name("inventory.nix")
STORE = "/nix/store"
HASH = "[0-9abcdfghijklmnpqrsvwxyz]{32}"
STORE_HASH = re.compile(rf"(?<![0-9a-zA-Z]){HASH}(?![0-9a-zA-Z])")
# The characters followed in a reference to a file of the flake.
SELF_NAME = r"[\w.@+=-]"
LONG_LINE = 160
# What fails to evaluate whatever the revision. Remove entries once they are fixed.
KNOWN_FAILURES = {
    "system/aarch64-darwin/checks/immich-recovery": "vectorchord is marked broken",
}
# Where to cut long lines, such as JSON: escaped newlines, objects, items, words.
SEPARATORS = [
    re.compile(rf"(?<={end})") for end in (r"\\n", r"\},", r"\];", "[,;]", r"\s")
]

Derivation = collections.namedtuple(
    "Derivation", "name outputs inputs sources system builder args env"
)
# One reason a target differs: `lines` are prefixed with "- " or "+ ".
Change = collections.namedtuple("Change", "item lines")


class ParityError(Exception):
    pass


# --- evaluation -------------------------------------------------------------


def run(*command, env=None):
    result = subprocess.run(
        command,
        check=False,
        capture_output=True,
        text=True,
        env=env and {**os.environ, **env},
    )
    if result.returncode != 0:
        errors = [
            line.strip()
            for line in result.stderr.splitlines()
            if line.strip().startswith("error:")
        ]
        raise ParityError(errors[-1] if errors else result.stderr.strip()[-500:])
    return result.stdout.strip()


def commit_working_tree():
    """Write the working tree as a commit object that no branch points to."""
    with tempfile.TemporaryDirectory() as directory:
        identity = {
            f"GIT_{role}_{field}": "parity"
            for role in ("AUTHOR", "COMMITTER")
            for field in ("NAME", "EMAIL")
        }
        env = {**identity, "GIT_INDEX_FILE": f"{directory}/index"}
        run("git", "read-tree", "HEAD", env=env)
        run("git", "add", "--all", ":/", env=env)
        tree = run("git", "write-tree", env=env)
        return run("git", "commit-tree", tree, "-p", "HEAD", "-m", "parity", env=env)


def snapshot(ref, jobs):
    root = run("git", "rev-parse", "--show-toplevel")
    rev = (
        commit_working_tree()
        if ref == "."
        else run("git", "rev-parse", "--verify", f"{ref}^{{commit}}")
    )
    flake = f"git+file://{root}?rev={rev}"
    metadata = json.loads(run("nix", "flake", "metadata", "--json", flake))
    locked = metadata["locked"]
    apply = INVENTORY.read_text()

    def evaluate(group, name=""):
        expression = f"({apply}) {json.dumps(group)} {json.dumps(name)}"
        return json.loads(
            run("nix", "eval", f"{flake}#.", "--json", "--apply", expression)
        )

    def evaluate_or_error(key):
        try:
            return evaluate(*key)
        except ParityError as error:
            return {"error": str(error)}

    outputs = evaluate("outputs")
    keys = [
        ("deploy", ""),
        *(("host", name) for name in outputs["hosts"]),
        *(("home", name) for name in outputs["homes"]),
        *(("system", name) for name in outputs["systems"]),
        *(("overlay", name) for name in outputs["hosts"]),
    ]
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        results = dict(zip(keys, pool.map(evaluate_or_error, keys)))
    return {
        "ref": ref,
        "self": {
            "path": metadata["path"],
            "masks": [
                locked["narHash"],
                rev,
                rev[:7],
                str(locked["lastModified"]),
                # A lone number is too common; JSON may sit inside JSON.
                f'revCount":{locked["revCount"]}',
                f'revCount\\":{locked["revCount"]}',
            ],
        },
        "outputs": outputs,
        "groups": {"/".join(filter(None, key)): results[key] for key in keys},
    }


def load(ref, jobs):
    if ref.endswith(".json"):
        return json.loads(pathlib.Path(ref).read_text())
    return snapshot(ref, jobs)


# --- derivations ------------------------------------------------------------


def parse_derivation(data, name):
    """Parse the ATerm text of a .drv, which is also a Python literal."""
    text = data.decode("latin-1")
    if not text.startswith("Derive("):
        raise ParityError(f"{name}: unsupported derivation format {text[:20]!r}")
    outputs, inputs, sources, system, builder, args, env = ast.literal_eval(text[6:])
    return Derivation(
        name.removesuffix(".drv")[33:],
        {output: (path, algo, digest) for output, path, algo, digest in outputs},
        dict(inputs),
        sources,
        system,
        builder,
        args,
        dict(env),
    )


def names_in(directory):
    """File names, decoded as the text of derivations is."""
    return [os.fsencode(name).decode("latin-1") for name in os.listdir(directory)]


class Side:
    """The derivations of one revision, with its own source made anonymous."""

    def __init__(self, self_path, masks=(), store=STORE):
        self.self_path = pathlib.Path(self_path)
        self.store = pathlib.Path(store)
        base = re.escape(self.self_path.name)
        # Snowfall copied the source again, as <hash>-<name of the first copy>.
        self.self_reference = re.compile(
            rf"{re.escape(STORE)}/(?:{HASH}-)?{base}((?:/+{SELF_NAME}+)*)(/?)"
        )
        self.masks = re.compile("|".join(map(re.escape, masks))) if masks else None
        self.contents = {}
        self.odd_names = None
        self.derivations = {}
        self.hashes = {}

    def derivation(self, path):
        if path not in self.derivations:
            name = os.path.basename(path)
            self.derivations[path] = parse_derivation(
                (self.store / name).read_bytes(), name
            )
        return self.derivations[path]

    def referenced_path(self, relative):
        """The path a reference means, or the closest directory containing it.

        SELF_NAME ends where other characters start, so the name may be cut
        short: `run` can stand for `run script`.
        """
        path = self.self_path
        parts = relative.split("/")
        if ".." in parts:
            return path
        for part in parts:
            is_directory = path.is_dir() and not path.is_symlink()
            names = names_in(path) if is_directory else []
            longer = (name[len(part) :] for name in names if name.startswith(part))
            if part not in names or any(
                rest and not re.match(SELF_NAME, rest) for rest in longer
            ):
                break
            path /= os.fsdecode(part.encode("latin-1"))
        return path

    def self_content(self, relative):
        if relative not in self.contents:
            if not self.self_path.is_dir():
                raise ParityError(f"{self.self_path} is gone, take the snapshot again")
            path = self.referenced_path(relative)
            entries = []
            # rglob() would list what a link points to.
            below = [] if path.is_symlink() else path.rglob("*")
            for file in sorted([path, *below]):
                name = str(file.relative_to(path))
                if file.is_symlink():
                    entries.append([name, "link", os.readlink(file)])
                elif file.is_file():
                    digest = hashlib.sha256(file.read_bytes()).hexdigest()
                    entries.append([name, os.access(file, os.X_OK), digest])
            digest = hashlib.sha256(json.dumps(entries).encode())
            self.contents[relative] = digest.hexdigest()[:12]
        return self.contents[relative]

    def has_odd_names(self):
        if self.odd_names is None:
            self.odd_names = any(
                not re.match(SELF_NAME, name) for name in names_in(self.self_path)
            )
        return self.odd_names

    def anonymous(self, text):
        def reference(match):
            relative = "/".join(filter(None, match[1].split("/")))
            # After "/" may follow a name that SELF_NAME does not start.
            if not relative and not (match[2] and self.has_odd_names()):
                return f"<self>{match[2]}"
            return f"<self>/{relative}#{self.self_content(relative)}{match[2]}"

        if self.self_path.name in text:
            text = self.self_reference.sub(reference, text)
        return self.masks.sub("<self-revision>", text) if self.masks else text

    def fields(self, path, describe):
        """The derivation as {field: text}; describe() names each input."""
        derivation = self.derivation(path)
        names = {}
        for output, (store_path, _, _) in derivation.outputs.items():
            names[os.path.basename(store_path)[:32]] = f"<output {output}>"
        inputs = []
        for input_path, wanted in derivation.inputs.items():
            description = describe(input_path)
            names[os.path.basename(input_path)[:32]] = f"<{description}>"
            for output in wanted:
                store_path = self.derivation(input_path).outputs[output][0]
                names[os.path.basename(store_path)[:32]] = f"<{description} {output}>"
                inputs.append(f"{description} {output}")

        def clean(text):
            text = STORE_HASH.sub(lambda match: names.get(match[0], match[0]), text)
            return self.anonymous(text)

        return {
            "outputs": "\n".join(
                f"{name} {algo} {digest}"
                for name, (_, algo, digest) in sorted(derivation.outputs.items())
            ),
            "inputs": "\n".join(sorted(inputs)),
            "sources": "\n".join(sorted({clean(path) for path in derivation.sources})),
            "system": derivation.system,
            "builder": clean(derivation.builder),
            **{f"args.{i}": clean(arg) for i, arg in enumerate(derivation.args)},
            **{f"env.{key}": clean(value) for key, value in derivation.env.items()},
        }

    def hash(self, path):
        if path not in self.hashes:
            derivation = self.derivation(path)
            _, algo, digest = derivation.outputs.get("out", ("", "", ""))
            if digest:
                # What a fixed-output derivation produces is known up front.
                identity = [derivation.name, algo, digest]
            else:
                if not all(output[0] for output in derivation.outputs.values()):
                    raise ParityError(f"{path}: content-addressed outputs")
                identity = [
                    derivation.name,
                    sorted(self.fields(path, self.hash).items()),
                ]
            self.hashes[path] = hashlib.sha256(
                json.dumps(identity).encode()
            ).hexdigest()
        return self.hashes[path]


# --- comparison -------------------------------------------------------------


def split_long(text, separators):
    if len(text) <= LONG_LINE or not separators:
        yield text
        return
    for part in filter(None, separators[0].split(text)):
        yield from split_long(part, separators[1:])


def split_lines(text):
    """Lines ending in a newline, long ones in pieces of which only the last does."""
    if text is None:
        return
    text = text.encode("latin-1").decode(errors="backslashreplace")
    for line in text.split("\n"):
        yield from split_long(line + "\n", SEPARATORS)


def diff_text(old, new):
    old, new = list(split_lines(old)), list(split_lines(new))
    matcher = difflib.SequenceMatcher(None, old, new, autojunk=False)
    for tag, old_start, old_end, new_start, new_end in matcher.get_opcodes():
        if tag != "equal":
            for sign, lines in (
                ("-", old[old_start:old_end]),
                ("+", new[new_start:new_end]),
            ):
                yield from (f"{sign} {line.removesuffix(chr(10))}" for line in lines)


class Comparison:
    def __init__(self, base, head):
        self.base = base
        self.head = head
        self.own_changes = {}

    def own_change(self, old, new):
        """What differs in this derivation itself, inputs named but not hashed."""
        if (old, new) not in self.own_changes:
            before = self.base.fields(old, lambda path: self.base.derivation(path).name)
            after = self.head.fields(new, lambda path: self.head.derivation(path).name)
            lines = []
            for field in sorted(before.keys() | after.keys()):
                changed = diff_text(before.get(field), after.get(field))
                lines += [f"{line[:2]}{field}: {line[2:]}" for line in changed]
            self.own_changes[old, new] = lines
        return self.own_changes[old, new]

    def paired_inputs(self, old, new):
        def by_name(side, path):
            groups = collections.defaultdict(dict)
            for drv in side.derivation(path).inputs:
                groups[side.derivation(drv).name][side.hash(drv)] = drv
            return groups

        before, after = by_name(self.base, old), by_name(self.head, new)
        for name in sorted(before.keys() & after.keys()):
            removed = [before[name][h] for h in before[name] if h not in after[name]]
            added = [after[name][h] for h in after[name] if h not in before[name]]
            # Uneven groups lose nothing: the extra input shows in own_change.
            yield from zip(removed, added)

    def changes(self, old, new):
        found, seen, queue = [], set(), [(old, new)]
        while queue:
            pair = queue.pop()
            if pair in seen or self.base.hash(pair[0]) == self.head.hash(pair[1]):
                continue
            seen.add(pair)
            lines = self.own_change(*pair)
            inputs = list(self.paired_inputs(*pair))
            queue += inputs
            if not lines and not inputs:
                lines = ["+ same text, but its inputs could not be paired"]
            if lines:
                found.append(Change(self.head.derivation(pair[1]).name, tuple(lines)))
        return found


def flatten(value, path=""):
    if isinstance(value, dict) and value:
        for key, child in value.items():
            yield from flatten(child, f"{path}/{key}" if path else key)
    elif isinstance(value, list) and value:
        for child in value:
            yield f"{path}/{child}", "present"
    else:
        yield path, value


def is_derivation(value):
    return isinstance(value, str) and value.startswith(STORE) and value.endswith(".drv")


def may_be_null(target):
    """inventory.nix reports null for a derivation here that fails to evaluate."""
    return target.startswith(("system/", "overlay/", "deploy/"))


def failed(target, value):
    return target.endswith("/error") or (value is None and may_be_null(target))


def compare(base, head, store=STORE):
    """Returns {target: [Change]} plus the targets that fail on both sides."""
    sides = [Side(s["self"]["path"], s["self"]["masks"], store) for s in (base, head)]
    comparison = Comparison(*sides)
    targets, failures = {}, []
    before, after = (
        dict(flatten({"outputs": s["outputs"], **s["groups"]})) for s in (base, head)
    )
    absent = object()
    for target in sorted(before.keys() | after.keys()):
        old, new = before.get(target, absent), after.get(target, absent)
        if absent not in (old, new) and failed(target, old) and failed(target, new):
            failures.append(target)
        if is_derivation(old) and is_derivation(new):
            targets[target] = comparison.changes(old, new)
        elif old == new:
            targets[target] = []
        else:
            lines = [
                f"{sign} {'null' if value is None else value}"
                for sign, value in (("-", old), ("+", new))
                if value is not absent
            ]
            targets[target] = [Change("", tuple(lines))]
    return targets, failures


# --- expected differences and report ----------------------------------------


class Rule:
    """Expects changed lines, by target, by derivation name and by content."""

    def __init__(self, reason, lines, targets=("*",), items=("*",)):
        self.reason = reason
        self.targets = targets
        self.items = items
        self.lines = [re.compile(line) for line in lines]
        self.used = set()

    def covers(self, target, item, line):
        if not any(fnmatch.fnmatchcase(target, glob) for glob in self.targets):
            return False
        if not any(fnmatch.fnmatchcase(item, glob) for glob in self.items):
            return False
        matched = {i for i, line_re in enumerate(self.lines) if line_re.fullmatch(line)}
        self.used |= matched
        return bool(matched)


def classify(targets, rules):
    """Group changes by content; keep only lines that no rule covers."""
    expected = collections.defaultdict(set)
    unexpected = collections.defaultdict(set)
    for target, changes in targets.items():
        for item, lines in changes:
            left = []
            for line in lines:
                covering = [rule for rule in rules if rule.covers(target, item, line)]
                for rule in covering:
                    expected[rule.reason].add(target)
                if not covering:
                    left.append(line)
            if left:
                unexpected[Change(item, tuple(left))].add(target)
    unused = [
        (rule.reason, line_re.pattern)
        for rule in rules
        for index, line_re in enumerate(rule.lines)
        if index not in rule.used
    ]
    return expected, unexpected, unused


def shorten(names, limit=6):
    names = sorted(names)
    text = ", ".join(f"`{name}`" for name in names[:limit])
    return text + (f" and {len(names) - limit} more" if len(names) > limit else "")


def report(base, head, targets, failures, rules, limit, known_failures):
    """Returns the Markdown report and the exit status it stands for."""
    expected, unexpected, unused = classify(targets, rules)
    fixed = sorted(set(known_failures) - set(failures))
    same = sum(
        not changes and target not in failures for target, changes in targets.items()
    )
    out = [
        f"# Flake parity: `{base['ref']}` → `{head['ref']}`",
        "",
        (
            f"{same} of {len(targets)} values are identical. "
            f"Differences: {len(unexpected)} unexpected, {len(expected)} expected. "
            f"Could not be compared: {len(failures)}."
        ),
    ]
    if unexpected:
        out += ["", "## Unexpected differences"]
        ranked = sorted(
            unexpected.items(), key=lambda entry: (-len(entry[1]), entry[0])
        )
        for change, affected in ranked[:limit]:
            out += ["", f"### {change.item or min(affected)}", ""]
            out += [f"In {len(affected)}: {shorten(affected)}", "", "```diff"]
            out += [line[:300] for line in change.lines[:limit]]
            if len(change.lines) > limit:
                out.append(f"# {len(change.lines) - limit} more lines")
            out.append("```")
        if len(ranked) > limit:
            out += ["", f"{len(ranked) - limit} more differences are not shown."]
    if expected:
        out += ["", "## Expected differences", ""]
        for reason, affected in expected.items():
            out.append(f"- {reason} In {len(affected)}: {shorten(affected)}")
    if unused:
        out += ["", "## Expected, but not found", ""]
        out += [f"- {reason} `{pattern}`" for reason, pattern in unused]
    if failures:
        out += ["", "## Fails to evaluate on both sides", ""]
        out += [
            f"- `{target}`{' (known)' if target in known_failures else ''}"
            for target in failures
        ]
    if fixed:
        out += ["", "## Listed as failing, but does not fail on both sides", ""]
        out += [f"- `{target}`" for target in fixed]
    if set(failures) - set(known_failures):
        status = 2
    else:
        status = 1 if unexpected or unused or fixed else 0
    return "\n".join(out) + "\n", status


def main():
    parser = argparse.ArgumentParser(
        description="Compare what this flake builds and exports between two revisions."
    )
    parser.add_argument("--jobs", type=int, default=4, help="parallel evaluations")
    commands = parser.add_subparsers(dest="command", required=True)
    command = commands.add_parser("snapshot", help="save one revision's outputs")
    command.add_argument("ref")
    command.add_argument("-o", "--output", required=True)
    command = commands.add_parser("compare", help="report what differs")
    command.add_argument("base")
    command.add_argument("head")
    command.add_argument("--expected", help="TOML file, see expected.toml")
    command.add_argument("--output", help="write the report here, not to stdout")
    command.add_argument(
        "--limit", type=int, default=40, help="lines and entries shown"
    )
    arguments = parser.parse_args()

    # Derivation graphs are deeper than the default limit.
    sys.setrecursionlimit(100_000)
    if arguments.command == "snapshot":
        result = snapshot(arguments.ref, arguments.jobs)
        pathlib.Path(arguments.output).write_text(json.dumps(result, indent=1))
        return 0
    rules = []
    if arguments.expected:
        data = tomllib.loads(pathlib.Path(arguments.expected).read_text())
        rules = [Rule(**rule) for rule in data["difference"]]
    base = load(arguments.base, arguments.jobs)
    head = load(arguments.head, arguments.jobs)
    text, status = report(
        base, head, *compare(base, head), rules, arguments.limit, KNOWN_FAILURES
    )
    if arguments.output:
        pathlib.Path(arguments.output).write_text(text)
    else:
        print(text, end="")
    return status


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ParityError as error:
        print(f"parity: {error}", file=sys.stderr)
        sys.exit(2)
    except Exception:  # noqa: BLE001
        # Python would exit with 1, which means "there are differences".
        traceback.print_exc()
        sys.exit(2)
