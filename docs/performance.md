# Full-scale benchmarks

## Baseline and revised implementation

The original version was `de3913f`, which includes the Compose setup. The revised version was `9b5c357`, which added the price history indexes. These measurements predate automatic inventory alert reconciliation. Both used Ruby 4.0.9 and PostgreSQL 16.16 in ARM64 Docker Compose on an Apple M3 Pro. Each fresh database had 101 stores, 226 products, and zero tracking events. All one million records in the same bundled CSV were accepted in each run.

### Import, replay, and retry

The timed full imports used `PGOPTIONS='-c synchronous_commit=off'` on the importer session for both versions. A pilot under the default synchronous commits processed about 339 rows/s on the original importer. The session override reduced the time spent waiting for WAL flushes between that importer's one million commits. With this setting, recently acknowledged transactions can be lost if PostgreSQL or its host crashes. The replay and interrupted-run retry used Compose's default synchronous commits.

| Fresh import | Wall time | Rows/s | Peak RSS | Import SQL calls | Event table | Event indexes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Original | 808.770 s | 1,236 | 111.8 MiB | 5,000,000 | 80.59 MiB | 34.91 MiB |
| Revised | 49.913 s | 20,035 | 109.4 MiB | 5,009 | 80.59 MiB | 34.92 MiB |

The original makes two lookups and one insert per record, with a transaction around each insert. The revised importer loads both catalogs once and writes batches of 1,000 records. Each batch uses one transaction, a checkpoint lock, one multi-row insert, and a checkpoint update. PostgreSQL statement counts cover the import's data and transaction commands. The revised checkpoint table used 16 KiB plus 32 KiB for its indexes. A separate revised run before adding the price indexes took 48.416 s. The table reports one timed run per version.

The unchanged replay took 1.022 s and left 1,000,000 events, with zero net inserts. In a separate fresh database, `SIGKILL` stopped the importer with 871,000 events and an incomplete checkpoint at CSV record 871,001. Retrying the unchanged file took 12.246 s, inserted the remaining 129,000 events, and marked record 1,000,001 complete. The same SQL export of every event's store, product, time, inventory, and price in insertion order produced identical output hashes in the clean and retried databases.

### Detail requests and indexes

The endpoints were `/products/6` (Green Dragon Ale, 4,441 inventory checks) and `/stores/1` (Bagshot Row, 10,051 inventory checks). Their history sizes were close to their respective medians of 4,426 and 9,897. I imported `price_checks_store_1.csv` into the revised page benchmark database. It added six price checks for Bagshot Row, two of which were for Green Dragon Ale.

| Version and detail page | Median HTTP time | SQL calls | Cached Active Record lookups | Rendered history rows |
| --- | ---: | ---: | ---: | ---: |
| Original product | 645.3 ms | 131 | 4,314 | 4,441 |
| Revised product | 15.2 ms | 8 | 0 | 52 |
| Original store | 3,792.7 ms | 9,139 | 10,966 | 10,051 |
| Revised store | 19.5 ms | 8 | 0 | 56 |

HTTP times include reading the full response over the published local port. I took the median of seven serial requests after one warm-up per endpoint. SQL calls count database round trips. Row counts come from the returned HTML tables.

With the existing single-column `product_id` and `store_id` indexes, PostgreSQL fetched the matching heap rows to apply the inventory or price predicate and sort the page results. I tested ordered partial indexes on `(product_id, event_time DESC NULLS LAST, id DESC)` and the equivalent store key for each history. The table shows median execution times from five warm `EXPLAIN (ANALYZE, BUFFERS)` runs per query, after `VACUUM (ANALYZE)` and one warm-up per query.

| History | Product page, ms | Product count, ms | Store page, ms | Store count, ms |
| --- | ---: | ---: | ---: | ---: |
| Inventory, existing indexes | 2.340 | 1.864 | 4.227 | 3.836 |
| Inventory, candidate partial indexes | 0.017 | 0.275 | 0.021 | 0.589 |
| Price, existing indexes | 1.569 | 1.828 | 3.306 | 3.484 |
| Price, added partial indexes | 0.006 | 0.006 | 0.007 | 0.007 |

I added the two price history indexes with `WHERE price_cents IS NOT NULL`. An ordered index scan serves each price page and an index-only scan serves its count in the measured database. Each index took 8 KiB after the inventory-only import and 16 KiB with the six sample price checks. These indexes add entries only for rows that include a price check. Before adding them, the revised HTTP medians were 21.7 ms for the product and 30.8 ms for the store. I deferred the inventory composites because each added 38.75 MiB and indexed every row of the bundled CSV to save about 4 ms of warm query time on the product page and 7 ms on the store page.

### Reproducing the measurements

1. Check out `de3913f` and `9b5c357` separately and start each using the [Compose development workflow](../README.md#local-development-with-docker-compose). Use distinct Compose project names and PostgreSQL volumes. For concurrent stacks, override both published ports (web `127.0.0.1:3000` and PostgreSQL `127.0.0.1:5433`) or remove the PostgreSQL port mapping and assign each stack a different web port. The stacks can also run one at a time with the default ports. Give both apps the same info log level and turn off verbose query logging for the benchmark.
2. Use a newly seeded database per fresh import. Restart PostgreSQL with `shared_preload_libraries=pg_stat_statements` and `pg_stat_statements.track_utility=on`, create that extension, and reset its statistics after seeding. Run `docker compose exec -T -e PGOPTIONS='-c synchronous_commit=off' web bin/rails tracking_events:import`. Measure wall time and peak resident memory in the Linux container. This run used a monotonic clock and the importer's `wait4` peak RSS. GNU `time -v` inside the container reports the same metrics. Use `pg_table_size('tracking_events')` and `pg_indexes_size('tracking_events')` immediately after import, before adding price checks.

   Use `pg_stat_statements` for the benchmark database to count the import's data and transaction commands. Exclude seeding, connection setup, schema introspection, and measurement probes. For the original, count the store lookup, product lookup, event insert, `BEGIN`, and `COMMIT` for each of the one million records, for 5,000,000 calls. For the revised import, count `BEGIN`, checkpoint lock, event insert, checkpoint update, and `COMMIT` for each of the 1,000 batches. Add nine calls for the two catalog reads, the initial checkpoint lookup, and the checkpoint creation and completion (one write, `BEGIN`, and `COMMIT` each), for 5,009 calls.

3. Run the replay and retry without the session override. For recovery, start the task in a separate seeded database, wait for a committed checkpoint, send `SIGKILL` to its Rails process, and rerun the same task. Compare row counts and `COPY (SELECT store_id, product_id, event_time, inventory_present, price_cents FROM tracking_events ORDER BY id) TO STDOUT` across the clean and recovered databases.
4. Import the small price CSV into the revised page database, vacuum and analyze the event table in each database, and request the two show URLs. Read query counts from the Rails `Completed` line. Count the `<tr>` elements inside each response's `<tbody>`. To inspect the revised plan, explain `SELECT * FROM tracking_events WHERE product_id = 6 AND price_cents IS NOT NULL ORDER BY event_time DESC NULLS LAST, id DESC LIMIT 50` and the matching `COUNT(*)` without ordering or a limit. Repeat with `store_id = 1` and with `inventory_present IS NOT NULL`.

## Import with automatic alert reconciliation

A read-only scan of the bundled CSV found 942,449 distinct store, product, and date combinations. Of these, 55,308 appear more than once and 18,062 include both in-stock and out-of-stock checks. Applying the alert rules to the CSV yields 27,167 qualifying streaks.

I ran `tracking_events:import` with the automatic refresh introduced in `292cd86` in ARM64 Docker Compose on an Apple M3 Pro with Ruby 4.0.9, PostgreSQL 16.16, and synchronous commits enabled. The separate seeded database started with 101 stores, 226 products, and no tracking history. The import took **49.815 s** from task invocation through completion, including **1.707 s** in inventory alert reconciliation. It accepted all 1,000,000 events and saved **27,167 inventory alerts**. The unchanged replay took **0.262 s**, processed zero records, and preserved the event count, alert IDs and contents, and completed checkpoint.

## Catalog requests

The catalog pages fetch counts with grouped queries. The product catalog preloads brands, and the brand detail page uses the same loaded products for its total and its table. Inventory counts include both stock outcomes and exclude price-only checks.

| Page | Before SELECTs | After SELECTs | Before median | After median |
| --- | ---: | ---: | ---: | ---: |
| `/` | 102 | 2 | 361.8 ms | 36.8 ms |
| `/stores` | 102 | 2 | 360.4 ms | 37.9 ms |
| `/products` | 272 | 3 | 494.9 ms | 40.5 ms |
| `/brands` | 46 | 2 | 11.4 ms | 3.2 ms |
| `/brands/6` | 9 | 3 | 14.4 ms | 11.0 ms |

I measured in-process Rails integration requests in Docker Compose with info logging, one warm-up and seven timed requests per page on each version. Both versions used the same database with 1,000,000 inventory checks and six price-only checks. The original product index also had 181 query-cache hits per request. The displayed rows and counts matched on every measured page.
