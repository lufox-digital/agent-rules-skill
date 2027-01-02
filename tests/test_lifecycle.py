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
