# Interview submission notes

## Objective one data

[Price tracking](README.md#first-objective-price-tracking) treats inventory checks and price checks as independent observations. The bundled CSV contains inventory checks with calendar dates. It has no price column.

All one million data rows match seeded stores and products. They contain 942,449 distinct address, product name, and date combinations. Of those, 55,308 occur more than once and 18,062 contain both in-stock and out-of-stock checks. The file provides no times within a date to order these checks.

## Objective one design

- Store one `TrackingEvent` per accepted CSV record. A combined record appears in both histories. Use `inventory_checks` for existing stock histories and counts and `price_checks` for price history. Each scope tests whether its value is present, including `false` and `0` respectively. Require at least one check per event and a nonnegative price when present in PostgreSQL. Check for legacy rows with neither value before validating the new constraint. See [tracking event storage](docs/adr/0001-store-checks-on-tracking-events.md).
- Keep `tracking_events:import` pointed at the bundled CSV by default and accept an optional path, for example `bin/rails 'tracking_events:import[path/to/checks.csv]'`.
- Extend the existing CSV importer with an optional `Price` column. Rows can supply an inventory check, a price check, or one of each.
- Interpret `Price` as a plain nonnegative USD decimal with at least one digit before the decimal point and up to two digits after it. Store exact integer `price_cents` up to `2,147,483,647`. A blank check value means that check was absent, and zero is a valid price. Reject the entire row if a supplied check value is invalid or both checks are absent.
- Validate headers before writing. Require `Address`, `Product Name`, `Date`, and at least one of `Inventory Present` and `Price`. Reject blank, duplicate, and unrecognized headers. Require `YYYY-MM-DD` dates, exact matches to store addresses and product names, and explicit case-insensitive inventory values `true`/`false`, `t`/`f`, or `1`/`0`.
- Skip invalid rows and report counts by reason with a bounded sample of row numbers. Fail the run for invalid headers or malformed CSV.
- Show dated inventory and price histories on the existing product and store detail pages, with the relevant store or product on each entry. Use Pagy with 50 records per history page and independent page parameters. Preload displayed associations and sort newest first, using record ID to break display ties.

## Tracking event imports

The importer creates one Tracking Event per accepted CSV record, including records with identical values. The SHA-256 digest of the file bytes and the CSV record number identify each source record. Retry protection applies to imports made by this version in the same database. Use a freshly seeded database to verify a full bundled import and replay.

The importer loads the store and product lookups once and streams the CSV in batches of 1,000 source records. Each batch locks the file's progress row in PostgreSQL and commits the events and checkpoint together. The checkpoint covers accepted and rejected records, including batches where every record was rejected. Reports count only records committed by the current run. A malformed CSV leaves earlier batches committed and discards the unfinished batch.

Keep the input unchanged throughout the run, including while the importer fingerprints it. An unchanged retry scans past the checkpoint and starts writing at the first uncommitted batch. A retry produces the same events as a clean run when store and product matches stay the same across attempts. Each attempt loads the current catalog, and the outcomes of committed records are final. A completed file returns after fingerprinting, even when supplied under another path.

The importer locks the checkpoint again at completion. For a CSV with an `Inventory Present` column, it runs the same reconciliation as `inventory_alerts:refresh` in the transaction that marks the checkpoint complete. Price-only imports skip this step. If reconciliation fails, the checkpoint stays open and an unchanged retry reconciles the saved event batches. Use the manual task to refresh history for a file whose checkpoint was completed before automatic refresh was added.

To replace a partial import, read `last_record_number` in `tracking_event_imports` for the original file's SHA-256 hex digest. Record 1 is the header. Put the header, corrected rejected records, and any records after the checkpoint into a new CSV and finish the import with that file. Once the replacement is imported, reusing the original can duplicate the records after its checkpoint. Editing the full file also changes its fingerprint and imports every accepted record again.

### Reset tracking events in Docker development

To start both CSV imports over, back up any tracking data you want to keep, then clear the events, import checkpoints, and inventory alerts together. The seeded stores, products, and brands stay available for matching.

```bash
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U retail \
  -d retail_test_project_development \
  -c 'TRUNCATE TABLE public.tracking_event_imports, public.tracking_events, public.inventory_alerts RESTART IDENTITY;'
```

Run the bundled inventory and sample price imports using the [Compose import commands](README.md#local-development-with-docker-compose). On a fresh seed, these files produce 1,000,006 tracking events and two completed import checkpoints.

## Objective one verification

- Use a small CSV with matching stores and products to verify inventory-only, price-only, and combined records. Include a zero price, an out-of-stock check, identical distinct source records, invalid headers, and invalid values. Verify that the scopes, stock counts, and independent pagination show each observation in the appropriate history.
- Verify that an unchanged replay adds zero events. Interrupt a batch after at least one successful commit, then verify a retry yields the same records as a clean run. Verify that two concurrent runs of the same file commit each batch once.

## Full-scale performance

The original version was `de3913f`, which includes the Compose setup. The revised version was `0140fdd` plus this change's price history indexes. Both used Ruby 4.0.9 and PostgreSQL 16.16 in ARM64 Docker Compose on an Apple M3 Pro. Each fresh database had 101 stores, 226 products, and zero tracking events. All one million records in the same bundled CSV were accepted in each run.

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

1. Check out `de3913f` and the revised commit separately and start each using the Compose development workflow. Use distinct Compose project names and PostgreSQL volumes. For concurrent stacks, override both published ports (web `127.0.0.1:3000` and PostgreSQL `127.0.0.1:5433`) or remove the PostgreSQL port mapping and assign each stack a different web port. The stacks can also run one at a time with the default ports. Give both apps the same info log level and turn off verbose query logging for the benchmark.
2. Use a newly seeded database per fresh import. Restart PostgreSQL with `shared_preload_libraries=pg_stat_statements` and `pg_stat_statements.track_utility=on`, create that extension, and reset its statistics after seeding. Run `docker compose exec -T -e PGOPTIONS='-c synchronous_commit=off' web bin/rails tracking_events:import`. Measure wall time and peak resident memory in the Linux container. This run used a monotonic clock and the importer's `wait4` peak RSS. GNU `time -v` inside the container reports the same metrics. Use `pg_table_size('tracking_events')` and `pg_indexes_size('tracking_events')` immediately after import, before adding price checks.

   Use `pg_stat_statements` for the benchmark database to count the import's data and transaction commands. Exclude seeding, connection setup, schema introspection, and measurement probes. For the original, count the store lookup, product lookup, event insert, `BEGIN`, and `COMMIT` for each of the one million records, for 5,000,000 calls. For the revised import, count `BEGIN`, checkpoint lock, event insert, checkpoint update, and `COMMIT` for each of the 1,000 batches. Add nine calls for the two catalog reads, the initial checkpoint lookup, and the checkpoint creation and completion (one write, `BEGIN`, and `COMMIT` each), for 5,009 calls.

3. Run the replay and retry without the session override. For recovery, start the task in a separate seeded database, wait for a committed checkpoint, send `SIGKILL` to its Rails process, and rerun the same task. Compare row counts and `COPY (SELECT store_id, product_id, event_time, inventory_present, price_cents FROM tracking_events ORDER BY id) TO STDOUT` across the clean and recovered databases.
4. Import the small price CSV into the revised page database, vacuum and analyze the event table in each database, and request the two show URLs. Read query counts from the Rails `Completed` line. Count the `<tr>` elements inside each response's `<tbody>`. To inspect the revised plan, explain `SELECT * FROM tracking_events WHERE product_id = 6 AND price_cents IS NOT NULL ORDER BY event_time DESC NULLS LAST, id DESC LIMIT 50` and the matching `COUNT(*)` without ordering or a limit. Repeat with `store_id = 1` and with `inventory_present IS NOT NULL`.

### Catalog requests

The catalog pages now fetch counts with grouped queries. The product catalog preloads brands, and the brand detail page uses the same loaded products for its total and its table. Inventory counts include both stock outcomes and exclude price-only checks.

| Page | Before queries | After queries | Before median | After median |
| --- | ---: | ---: | ---: | ---: |
| `/` | 102 | 2 | 361.8 ms | 36.8 ms |
| `/stores` | 102 | 2 | 360.4 ms | 37.9 ms |
| `/products` | 272 | 3 | 494.9 ms | 40.5 ms |
| `/brands` | 46 | 2 | 11.4 ms | 3.2 ms |
| `/brands/6` | 9 | 3 | 14.4 ms | 11.0 ms |

I measured in-process Rails integration requests in Docker Compose with info logging, one warm-up and seven timed requests per page on each version. Both versions used the same database with 1,000,000 inventory checks and six price-only checks. Query counts are database SELECTs. The original product index also had 181 query-cache hits per request. The displayed rows and counts matched on every measured page.

## Objective two assumptions

- Evaluate inventory checks with an `event_time` in ascending order for each store and product. Skip undated and price-only checks. Compare consecutive observations even when their dates are days apart.
- Count a timestamp once. Every inventory check at that timestamp must be out of stock for it to extend the streak. Any in-stock check at that timestamp breaks the streak. The bundled CSV provides dates only, and row order supplies no within-date chronology.
- Create one alert on the second timestamp in an out-of-stock streak. A later in-stock observation allows a new streak to trigger another alert.
- Save the alert in the app for the product's brand. The index and detail pages show the brand, store, product, and triggering observations.
- Reconcile alerts when late inventory checks change prior streaks. Remove an alert if the new sequence no longer supports it. A later recovery leaves the alert in history if the triggering streak still qualifies.
- Include inventory checks that were already in the database when the feature shipped, including streaks that ended before alerts existed.
- Refresh after a CSV with an `Inventory Present` column finishes. An interrupted import keeps any committed event batches. The next successful inventory import or a manual refresh includes those batches. Each refresh uses the committed history visible when it runs. See the [alert refresh decision](docs/adr/0002-reconcile-inventory-alerts-at-import-completion.md).
- A read-only scan of the bundled CSV yielded 27,167 qualifying streaks under these rules. Use this as the expected alert count for a fresh seed followed by that import.

### Objective two import verification

I ran `tracking_events:import` in ARM64 Docker Compose on an Apple M3 Pro with Ruby 4.0.9, PostgreSQL 16.16, and synchronous commits enabled. The separate seeded database started with 101 stores, 226 products, and no tracking history. The import took **49.815 s** from task invocation through completion, including **1.707 s** in inventory alert reconciliation. It accepted all 1,000,000 events and saved **27,167 inventory alerts**. The unchanged replay took **0.262 s**, processed zero records, and preserved the event count, alert IDs and contents, and completed checkpoint.
