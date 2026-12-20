# 01: Backfill and browse inventory alerts

**What to build:** Run `inventory_alerts:refresh` to bring up an alert index and detail pages from inventory history already in the database. Each Inventory Alert identifies the product's brand, the store, and the two observations that triggered it. A later refresh reflects corrections to that history.

**Blocked by:** None (can start immediately)

**Status:** complete

The alert integration suite passed in isolated Docker Compose with 5 tests and 55 assertions.

- [x] Use a set-based PostgreSQL query to evaluate timed Inventory Checks in `event_time` order for each store and product. Skip price-only and undated checks. A check that supplies both inventory and price still contributes its inventory observation.
- [x] Count each timestamp at most once. All its Inventory Checks must report out of stock for the timestamp to extend the streak. Any in-stock check at that timestamp breaks it. Consecutive observations can be days apart.
- [x] Create one Inventory Alert at the second timestamp of each Out-of-stock streak, including historical streaks that have ended. Store both triggering timestamps, and enforce uniqueness by store, product, and second timestamp in PostgreSQL.
- [x] Refresh atomically from a consistent snapshot of committed events and serialize concurrent refreshes. Repeating the refresh preserves the IDs of alerts whose triggers still qualify. Update their triggering evidence as needed and remove stale alerts when a late check invalidates them. An in-stock check after the trigger leaves the qualifying alert in history.
- [x] Provide a paginated, read-only `/alerts` index with links to `/alerts/:id`. Show the brand, store, product, and triggering observations on both pages.
- [x] Verify the task-to-page flow on small histories with out-of-order rows, tied timestamps, intervening price-only checks, multiple store and product pairs, a streak reset, and a late correction. Update the documented development reset to clear saved alerts along with tracking events and import checkpoints.
