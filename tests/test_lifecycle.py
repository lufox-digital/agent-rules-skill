#!/usr/bin/env -S uv run --script
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Regression tests for local lifecycle contracts."""

import json
import runpy
import tempfile
import unittest
from pathlib import Path


def load(name):
    return runpy.run_path(
        str(Path(__file__).resolve().parents[1] / "skills/agent-rules/scripts" / name)
    )


class LifecycleTests(unittest.TestCase):
    def test_markdown_snapshot_and_impact(self):
        import sqlite3

        graph = load("graph.py")
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "rules.md"
            src.write_text(
                "~~~~text\n```rule-json\nignored\n```\n~~~~\n"
                '  ~~~ rule-json\n{"id":"a","type":"adr"}\n  ~~~~\n'
                '```rule-json\n[{"id":"b","type":"rule","derived_from":["a"],'
                '"verified_by":["c"],"implemented_by":["d"]},'
                '{"id":"c","type":"check"},{"id":"d","type":"file"}]\n```\n'
            )
            graph["build"](db, [src])
            db.execute("begin")
            result = graph["query"](db, "impact", "a")
            self.assertTrue(db.in_transaction)
            db.rollback()
            self.assertEqual(set(result["nodes"]), set("abcd"))
            src.write_text(src.read_text() + "~~~rule-json\n{}")
            with self.assertRaisesRegex(ValueError, "unclosed"):
                graph["build"](db, [src])
            self.assertEqual(result, graph["query"](db, "impact", "a"))

    def test_query_arguments(self):
        import subprocess
        import sys

        script = (
            Path(__file__).resolve().parents[1] / "skills/agent-rules/scripts/graph.py"
        )
        with tempfile.TemporaryDirectory() as tmp:

            def cli(*args):
                return subprocess.run(
                    [sys.executable, script, "index.sqlite", *args],
                    cwd=tmp,
                    capture_output=True,
                    check=False,
                )

            self.assertEqual(cli("check").returncode, 2)
            self.assertFalse((Path(tmp) / "index.sqlite").exists())
            (Path(tmp) / "a.json").write_text('{"id":"a","type":"rule"}')
            self.assertEqual(cli("build", "a.json").returncode, 0)
            self.assertEqual(
                cli("build", "a.json").returncode, 0
            )  # Reuse our marked file.
            for args in (
                ("why", "a", "b"),
                ("search", ""),
                ("impact",),
                ("check", "x"),
            ):
                self.assertEqual(cli(*args).returncode, 2)
            self.assertEqual(cli("why", "a").returncode, 0)

    def test_foreign_database(self):
        import sqlite3

        graph = load("graph.py")
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.execute("create table node(id text primary key, name text, status text)")
        db.execute("insert into node values ('keep','original','active')")
        db.commit()
        original = list(db.iterdump())
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "rules.json"
            src.write_text('{"id":"a","type":"rule"}')
            with self.assertRaisesRegex(ValueError, "foreign"):
                graph["build"](db, [src])
        self.assertEqual(list(db.iterdump()), original)

    def test_graph(self):
        import sqlite3

        graph = load("graph.py")
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "source.json"
            src.write_text(
                json.dumps(
                    [
                        {"id": "new", "type": "adr", "supersedes": ["old"]},
                        {"id": "old", "type": "adr"},
                    ]
                )
            )
            graph["build"](db, [src])
            expected = graph["query"](db, "export", "")
            self.assertEqual(expected["nodes"]["old"][1], "historical")
            src.write_text(
                json.dumps([{"id": "new", "type": "adr", "supersedes": ["missing"]}])
            )
            with self.assertRaises(ValueError):
                graph["build"](db, [src])
            self.assertEqual(expected, graph["query"](db, "export", ""))
            src.write_text("[]")
            with self.assertRaisesRegex(ValueError, "empty"):
                graph["build"](db, [src])
            self.assertEqual(expected, graph["query"](db, "export", ""))


if __name__ == "__main__":
    unittest.main()
