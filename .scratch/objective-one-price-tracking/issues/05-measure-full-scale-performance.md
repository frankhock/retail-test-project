# 05: Measure full-scale import and history performance

**What to build:** Measure the original and revised importer and detail pages on the bundled million-row CSV. Use the results to decide which query or index changes earn their cost.

**Blocked by:** 02: Resume interrupted CSV imports from the last committed batch, 04: Paginate inventory and price histories independently

**Status:** complete

The [performance notes](../../../NOTES.md#full-scale-performance) record the results, index decision, and reproduction steps.

- [x] Compare fresh imports of the original and revised versions in equivalent seeded Compose databases. Record elapsed time, rows per second, peak importer memory, SQL statement counts, and table and index sizes.
- [x] Time unchanged replay and interrupted-run retry on the revised importer. Verify zero net inserts on replay and the same final records after a retry as after a clean run.
- [x] Compare request time, SQL query count, and rendered row count for representative product and store detail pages. Use a small price CSV to exercise price history on the revised version.
- [x] Inspect query plans and document the index decision in the submission notes. For any index added, record the change in query time and added storage or write cost.
