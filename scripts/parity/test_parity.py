"""Run with: python3 -m unittest discover scripts/parity"""

import json
import pathlib
import tempfile
import unittest

import parity

DIGITS = "0123456789abcdfghijklmnpqrsvwxyz"


class Revision:
    """One revision's snapshot, with its derivations in a temporary store."""

    def __init__(self, store, number, source):
        self.store = store
        self.number = number
        self.count = 0
        self.source = f"{self.new_hash()}-source"
        for name, content in source.items():
            path = store / self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)

    def new_hash(self):
        # Never repeats, as every store path of a changed flake is new.
        self.count += 1
        return (DIGITS[self.number] + DIGITS[self.count]) * 16

    def derive(self, name, text="", inputs=(), fixed="", args=("-e",), env=()):
        """Writes a derivation and returns (drv path, output path)."""
        out = f"/nix/store/{self.new_hash()}-{name}"
        drv = f"/nix/store/{self.new_hash()}-{name}.drv"
        references = " ".join(output for _, output in inputs)
        fields = [
            [("out", out, "sha256" if fixed else "", fixed)],
            [(path, ["out"]) for path, _ in inputs],
            [],
            "x86_64-linux",
            "/bin/sh",
            list(args),
            [("out", out), ("text", f"{text} {references}"), *env],
        ]
        body = ",".join(self.aterm(field) for field in fields)
        (self.store / drv.removeprefix("/nix/store/")).write_text(f"Derive({body})")
        return drv, out

    def aterm(self, value):
        if isinstance(value, str):
            return json.dumps(value)
        joined = ",".join(map(self.aterm, value))
        return f"[{joined}]" if isinstance(value, list) else f"({joined})"

    def snapshot(self, groups, outputs=None):
        return {
            "ref": f"r{self.number}",
            "self": {
                "path": str(self.store / self.source),
                "masks": [f"rev{self.number}"],
            },
            "outputs": outputs or {},
            "groups": groups,
        }


class ParityTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.store = pathlib.Path(directory.name)

    def revisions(self, old=None, new=None):
        return (
            Revision(self.store, 1, old or {"a.txt": "a"}),
            Revision(self.store, 2, new or {"a.txt": "a"}),
        )

    def changes(self, base, head):
        targets, _ = parity.compare(base, head, str(self.store))
        return {
            target: [(change.item, list(change.lines)) for change in changes]
            for target, changes in targets.items()
            if changes
        }

    def compare_builds(self, build, **sources):
        """build(revision, is_new) returns the drv of the only host."""
        return self.changes(
            *(
                revision.snapshot({"host": {"system": build(revision, index == 1)[0]}})
                for index, revision in enumerate(self.revisions(**sources))
            )
        )

    def test_new_store_paths_alone_are_identical(self):
        def build(revision, _):
            return revision.derive("host", "x", [revision.derive("dep", "y")])

        self.assertEqual(self.compare_builds(build), {})

    def test_reports_the_cause_and_not_its_dependents(self):
        def build(revision, is_new):
            dep = revision.derive("dep", "new" if is_new else "old")
            return revision.derive("host", "x", [revision.derive("middle", "y", [dep])])

        self.assertEqual(
            self.compare_builds(build),
            {"host/system": [("dep", ["- env.text: old ", "+ env.text: new "])]},
        )

    def test_reports_an_added_input(self):
        def build(revision, is_new):
            extra = [revision.derive("extra")] if is_new else []
            return revision.derive("host", "x", [revision.derive("dep"), *extra])

        [(item, lines)] = self.compare_builds(build)["host/system"]
        self.assertEqual(item, "host")
        self.assertIn("+ inputs: extra out", lines)

    def test_a_fixed_output_is_compared_by_its_output(self):
        def build(revision, is_new):
            mirror = "mirror" if is_new else "origin"
            return revision.derive(
                "host", "x", [revision.derive("src", mirror, fixed="ab")]
            )

        self.assertEqual(self.compare_builds(build), {})

    def test_the_flake_source_counts_by_referenced_content(self):
        def build(revision, _):
            return revision.derive("host", f"cat /nix/store/{revision.source}/a.txt")

        unrelated = {"a.txt": "a", "b.txt": "b"}
        self.assertEqual(self.compare_builds(build, new=unrelated), {})
        self.assertIn(
            "host/system", self.compare_builds(build, new={"a.txt": "changed"})
        )

    def test_the_flake_source_counts_with_modes_links_and_odd_names(self):
        def build(revision, _):
            path = f"/nix/store/{revision.source}"
            return revision.derive("host", f"{path}/dir '{path}/odd name.txt'")

        # `odd` exists too, so where the name was cut is not a missing file.
        files = {"dir/run": "a", "odd": "a", "odd name.txt": "a"}
        self.assertEqual(self.compare_builds(build, old=files, new=files), {})
        renamed = {**files, "odd name.txt": "changed"}
        self.assertIn("host/system", self.compare_builds(build, old=files, new=renamed))

        for change in (
            lambda file: file.chmod(0o755),
            lambda file: (file.unlink(), file.symlink_to("elsewhere")),
        ):
            old, new = self.revisions(old=files, new=files)
            change(self.store / new.source / "dir/run")
            sides = [
                side.snapshot({"host": {"system": build(side, None)[0]}})
                for side in (old, new)
            ]
            self.assertIn("host/system", self.changes(*sides))

    def test_a_name_the_pattern_cannot_follow_counts_by_its_directory(self):
        for name, reference in (
            ("[data].txt", "/[data].txt"),
            ("[data].txt", "/'[data].txt'"),
            ("\u05d0", "/\u05d0"),
            ("a.txt", "//a.txt"),
        ):

            def build(revision, _, reference=reference):
                text = f"/nix/store/{revision.source}{reference}"
                return revision.derive("host", text.encode().decode("latin-1"))

            self.setUp()  # A store without the files of the previous name.
            old, new = {name: "a", "dir/b": "b"}, {name: "changed", "dir/b": "b"}
            self.assertEqual(self.compare_builds(build, old=old, new=old), {})
            self.assertIn("host/system", self.compare_builds(build, old=old, new=new))

    def test_the_target_of_a_link_is_not_read(self):
        outside = self.store / "outside"
        outside.mkdir()

        def build(revision, is_new):
            (outside / "file").write_text("new" if is_new else "old")
            source = self.store / revision.source
            (source / "dir").mkdir()
            side = parity.Side(source, store=self.store)
            digests = []
            for name, target in (
                ("file", outside / "file"),
                ("directory", outside),
                ("dir/nested", outside),
            ):
                (source / name).symlink_to(target)
                reference = f"/nix/store/{revision.source}/{name}"
                digests.append(side.anonymous(reference))
            digests.append(side.anonymous(f"/nix/store/{revision.source}/dir"))
            return revision.derive("host", " ".join(digests))

        self.assertEqual(self.compare_builds(build), {})

    def test_every_own_change_shows_next_to_a_changed_input(self):
        long = "word " * 50
        for old, new in (
            ({"text": long}, {"text": long.replace("word word", "word  word", 1)}),
            ({"text": f"{long},b"}, {"text": f"{long},\nb"}),
            ({"args": ["a\nb"]}, {"args": ["a", "b"]}),
            ({}, {"env": [("empty", "")]}),
        ):

            def build(revision, is_new, old=old, new=new):
                dep = revision.derive("dep", "new" if is_new else "old")
                return revision.derive("host", inputs=[dep], **(new if is_new else old))

            items = [item for item, _ in self.compare_builds(build)["host/system"]]
            self.assertEqual(sorted(items), ["dep", "host"], new)

    def test_a_second_copy_of_the_source_is_the_same_source(self):
        def build(revision, is_new):
            prefix = "" if is_new else f"{'z' * 32}-"
            return revision.derive(
                "host", f"/nix/store/{prefix}{revision.source}/a.txt"
            )

        self.assertEqual(self.compare_builds(build), {})

    def test_the_revision_is_masked(self):
        def build(revision, _):
            return revision.derive("host", f"rev{revision.number}")

        self.assertEqual(self.compare_builds(build), {})

    def test_reports_values_and_names(self):
        old, new = self.revisions()
        changed = self.changes(
            old.snapshot({"home": {"stateVersion": "1"}}, {"hosts": ["a", "b"]}),
            new.snapshot({"home": {"stateVersion": "2"}}, {"hosts": ["a"]}),
        )
        self.assertEqual(
            changed,
            {
                "home/stateVersion": [("", ["- 1", "+ 2"])],
                "outputs/hosts/b": [("", ["- present"])],
            },
        )

    def test_failures_on_both_sides_are_listed_and_new_ones_are_changes(self):
        old, new = self.revisions()
        fine = old.derive("check")[0]
        targets, failures = parity.compare(
            old.snapshot({"system/x": {"a": None, "b": fine}}),
            new.snapshot({"system/x": {"a": None, "b": None}}),
            str(self.store),
        )
        self.assertEqual(failures, ["system/x/a"])
        self.assertEqual(targets["system/x/a"], [])
        self.assertEqual(targets["system/x/b"][0].lines, (f"- {fine}", "+ null"))

    def test_different_errors_on_both_sides_are_a_failure_and_a_change(self):
        old, new = self.revisions()
        sides = [
            side.snapshot({"host/x": {"error": f"in {side.source}"}})
            for side in (old, new)
        ]
        targets, failures = parity.compare(*sides, str(self.store))
        self.assertEqual(failures, ["host/x/error"])
        text, status = parity.report(*sides, targets, failures, [], 10, {})
        self.assertEqual(status, 2)
        self.assertIn("1 of 2 values are identical", text)
        self.assertIn(f"+ in {new.source}", text)

    def test_unknown_derivation_formats_are_refused(self):
        with self.assertRaises(parity.ParityError):
            parity.parse_derivation(b'DrvWithVersion("x",[])', f"{'a' * 32}-x.drv")


class RuleTest(unittest.TestCase):
    def setUp(self):
        self.targets = {
            "host/a": [parity.Change("registry", ("- self", "- other"))],
            "host/b": [],
        }

    def classify(self, **rule):
        return parity.classify(self.targets, [parity.Rule("Because.", **rule)])

    def test_a_rule_covers_only_the_lines_it_names(self):
        expected, unexpected, unused = self.classify(lines=["- self"])
        self.assertEqual(expected, {"Because.": {"host/a"}})
        self.assertEqual(
            unexpected, {parity.Change("registry", ("- other",)): {"host/a"}}
        )
        self.assertEqual(unused, [])

    def test_a_rule_must_match_the_whole_line_target_and_item(self):
        for rule in (
            {"lines": ["- sel"]},
            {"lines": ["- self"], "targets": ["home/*"]},
            {"lines": ["- self"], "items": ["other"]},
        ):
            expected, _, unused = self.classify(**rule)
            self.assertEqual(expected, {}, rule)
            self.assertEqual(unused, [("Because.", rule["lines"][0])])

    def test_the_report_passes_only_without_surprises(self):
        def status(*lines):
            rules = [parity.Rule("Because.", lines)]
            sides = {"ref": "a"}, {"ref": "b"}
            return parity.report(*sides, self.targets, [], rules, 10, {})[1]

        self.assertEqual(status("- self", "- other"), 0)
        self.assertEqual(status("- self"), 1)
        self.assertEqual(status("- self", "- other", "- never seen"), 1)

    def test_only_known_failures_pass(self):
        def status(failures, known):
            sides = {"ref": "a"}, {"ref": "b"}
            return parity.report(*sides, {"x": []}, failures, [], 10, known)[1]

        self.assertEqual(status(["x"], ["x"]), 0)
        self.assertEqual(status(["x"], []), 2)
        self.assertEqual(status([], ["x"]), 1)


if __name__ == "__main__":
    unittest.main()
