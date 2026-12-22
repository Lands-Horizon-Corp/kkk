---
name: sync-docs
description: End-of-task/session routine to update the knowledge base so memory stays accurate. Use when finishing a feature or ending a session.
---

# Sync docs

Delegate to the `docs-keeper` agent with a 2–3 line summary of what changed. It will update systems pages, architecture, ADRs, `docs/INDEX.md`, and prepend a `docs/journal.md` entry (changes, why, next steps).

Verify afterwards: INDEX links resolve, no stale API signatures in touched system pages.
