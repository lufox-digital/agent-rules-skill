#!/usr/bin/env -S uv run --script
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: Lufox Digital GmbH
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Rebuild or query a local SQLite index of typed architecture records."""

import argparse
import json
import sqlite3
from pathlib import Path

REL = [
    "derived_from",
    "depends_on",
    "supersedes",
    "applies_to",
    "verified_by",
    "implemented_by",
    "conflicts_with",
]


def fence(line):
    text = line.lstrip(" ")
    if len(line) - len(text) > 3 or not text.startswith(("```", "~~~")):
        return None
    rest = text.lstrip(text[0])
    if text[0] == "`" and "`" in rest:
        return None
    return text[: len(text) - len(rest)], rest.strip()


def markdown_blocks(source):
    lines = iter(source.splitlines())
    for line in lines:
        opening = fence(line)
        if not opening:
            continue
        marker, info = opening
        block = []
        for content in lines:
            closing = fence(content)
            if closing and closing[0].startswith(marker) and not closing[1]:
                break
            block.append(content)
        else:
            raise ValueError("unclosed Markdown fence")
        if info == "rule-json":
            yield "\n".join(block)


def records(paths):
    for path in sorted(paths):
        source = path.read_text(encoding="utf-8")
        blocks = markdown_blocks(source) if path.suffix.lower() == ".md" else [source]
        for block in blocks:
            data = json.loads(block)
            yield from data if isinstance(data, list) else [data]


GRAPH_ID = 0x4C584752  # LXGR, SQLite application_id


def check_destination(db):
    identity = db.execute("pragma application_id").fetchone()[0]
    objects = set(
        db.execute(
            "select type, name from sqlite_schema where name not glob 'sqlite_*'"
        )
    )
    if not identity and not objects:
        db.execute(f"pragma application_id={GRAPH_ID}")
    elif identity != GRAPH_ID or objects != {("table", "node"), ("table", "edge")}:
        raise ValueError("foreign database: choose a new graph file")


def build(db, paths):
    db.execute("pragma foreign_keys=on")
    with db:
        db.execute("begin immediate")
        check_destination(db)
        db.execute(
            "create table if not exists node(id text primary key, type text, status text)"
        )
        db.execute(
            "create table if not exists edge(src text references node, rel text, dst text references node,primary key(src,rel,dst))"
        )
        db.execute("delete from edge")
        db.execute("delete from node")
        edges = []
        for r in records(paths):
            if (
                set(r) - set(REL) - {"id", "type", "status"}
                or not r["id"]
                or not r["type"]
            ):
                raise ValueError("invalid node")
            db.execute(
                "insert into node values(?,?,?)",
                (r["id"], r["type"], r.get("status", "active")),
            )
            for rel in REL:
                if not isinstance(r.get(rel, []), list):
                    raise TypeError(rel)
                edges.extend((r["id"], rel, dst) for dst in r.get(rel, []))
        if not db.execute("select 1 from node limit 1").fetchone():
            raise ValueError("empty graph source")
        for edge in sorted(edges):
            if not db.execute("select 1 from node where id=?", (edge[2],)).fetchone():
                raise ValueError(f"broken reference {edge}")
            db.execute("insert into edge values(?,?,?)", edge)
        db.execute(
            "update node set status='historical' where id in (select dst from edge where rel='supersedes')"
        )


def query(db, action, key):
    db.execute("savepoint graph_snapshot")
    try:
        return read_snapshot(db, action, key)
    finally:
        db.execute("release graph_snapshot")


def read_snapshot(db, action, key):
    nodes = {row[0]: row[1:] for row in db.execute("select * from node order by id")}
    edges = list(db.execute("select * from edge order by src,rel,dst"))
    if action == "check":
        if not nodes or list(db.execute("pragma foreign_key_check")):
            raise ValueError("empty or inconsistent graph")
        return {"nodes": len(nodes), "edges": len(edges)}
    if action == "export":
        return {"nodes": nodes, "edges": edges}
    if action == "search":
        return [n for n in nodes if key.lower() in n.lower()]
    if key not in nodes:
        raise ValueError("unknown id")
    return traverse(nodes, edges, action, key)


def traverse(nodes, edges, action, key):
    seen = {key}
    links = set()
    todo = [key]
    while todo:
        current = todo.pop()
        for src, rel, dst in edges:
            if current == src and (
                action != "impact" or rel in ("verified_by", "implemented_by")
            ):
                other = dst
            elif current == dst and action != "why":
                other = src
            else:
                continue
            links.add((src, rel, dst))
            if other not in seen and action != "related":
                todo.append(other)
            seen.add(other)
    return {"nodes": {k: nodes[k] for k in sorted(seen)}, "edges": sorted(links)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("database", type=Path)
    parser.add_argument(
        "action",
        choices=["build", "check", "export", "search", "impact", "related", "why"],
    )
    parser.add_argument("items", nargs="*")
    args = parser.parse_args()
    database = args.database.resolve()
    if (
        not database.is_relative_to(Path.cwd())
        or args.database.is_symlink()
        or database.suffix != ".sqlite"
    ):
        parser.error("use a dedicated .sqlite file inside the working directory")
    if args.action == "build":
        if not args.items:
            parser.error("provide source files")
        db = sqlite3.connect(database)
        build(db, map(Path, args.items))
        args.action = "check"
    else:
        expected = 0 if args.action in ("check", "export") else 1
        if len(args.items) != expected or any(not item.strip() for item in args.items):
            parser.error(f"{args.action} requires {expected} argument(s)")
        if not database.is_file():
            parser.error(f"missing graph database: {database.name}")
        db = sqlite3.connect(database.as_uri() + "?mode=ro", uri=True)
    print(
        json.dumps(query(db, args.action, next(iter(args.items), "")), sort_keys=True)
    )
