# QA runtime gate inventory

426 public functions; 8435 SQL decision lines; 542 deployed source references.

Generated with `node scripts/staging/runtime-gate-inventory.mjs <authorized-function-export.json>`. Definition MD5 is the PostgreSQL definition hash, used for concurrency guards rather than evidence integrity. SHA-256 remains required for source snapshots.

See [reviewed before/after matrix](../RUNTIME_GATES_CONSOLIDATION.md) and [machine-readable inventory](inventory.json). Categories in the raw index describe the historical baseline; the matrix defines current operational disposition. No function is declared DEAD_CODE merely because no static caller was found. Dynamic clients remain an audit limitation.
