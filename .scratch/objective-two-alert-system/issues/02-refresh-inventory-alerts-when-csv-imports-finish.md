# 02: Refresh inventory alerts when CSV imports finish

**What to build:** A successful inventory CSV import updates the alert pages automatically. If an import or its alert refresh fails, retrying the unchanged file brings the alerts up to date using the event batches already committed.

**Blocked by:** 01: Backfill and browse inventory alerts

**Status:** ready-for-agent

- [ ] Run the same reconciliation used by `inventory_alerts:refresh` once when a CSV with an `Inventory Present` column finishes. A CSV with only a `Price` check column skips the refresh. An unchanged replay of a completed file retains the existing fast path.
- [ ] Commit the refresh and the completed import checkpoint together. If the refresh fails, event batches already committed remain available and retrying the unchanged file completes the refresh without duplicating events or alerts.
- [ ] Verify that an interrupted import retains its committed history and that a successful retry brings the alert pages in line with that history. Verify that concurrent completion or manual refresh does not introduce duplicate alerts or leave stale results after the final successful refresh.
- [ ] Import the bundled million-row CSV into a fresh seeded Compose database. Verify that it yields 27,167 Inventory Alerts and that an unchanged replay preserves them. Record total import and refresh time in the interview notes.
