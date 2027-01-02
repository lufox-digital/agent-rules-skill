<!-- SPDX-License-Identifier: CC-BY-SA-4.0 -->
<!-- SPDX-FileCopyrightText: Lufox Digital GmbH -->
# Operational graph

Use the two-step uv command in SKILL.md for each operation. Replace the arguments after graph.py for queries.

Provide graph.py an ignored .sqlite file under the working directory, then build and an explicit
list of reviewed JSON files or Markdown files with fenced rule-json blocks.
Use an object or array per block. Declare skill and topic nodes too.

```rule-json
[
  {"id":"ADR-42","type":"adr","status":"active"},
  {"id":"RULE-HTTP","type":"rule","derived_from":["ADR-42"],"verified_by":["CHECK-HTTP"]},
  {"id":"CHECK-HTTP","type":"checkpoint"}
]
```

Each relationship is a list of IDs. Supported types are derived_from,
depends_on, supersedes, applies_to, verified_by, implemented_by and
conflicts_with. A superseded decision becomes historical. Preserve it for
traceability. Only use active rules in current reviews. Broken references
abort the rebuild. Discard a failed build's results and repair the source.

After building, use the same filename followed by check, export, search TERM,
related ID, impact ID or why ID. Impact walks incoming dependencies and follows outgoing verified_by and implemented_by links. Why walks
outgoing links. Check graph impact before changing an ADR. Supply applicable
reviews to the harness policy and include affected tests in the change suite.
Build into a new file for the first run. A rebuild requires a marked graph
index with only the node and edge tables. For an older unmarked index,
choose a new path and rebuild from the reviewed sources.
Keep SQLite and private notes out of the committed source.
