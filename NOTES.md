# Interview submission notes

## Objective one data

[Price tracking](README.md#first-objective-price-tracking) treats inventory checks and price checks as independent observations. The bundled CSV contains inventory checks with calendar dates. It has no price column.

All one million data rows match seeded stores and products. They contain 942,449 distinct address, product name, and date combinations. Of those, 55,308 occur more than once and 18,062 contain both in-stock and out-of-stock checks. The file provides no times within a date to order these checks.

## Objective one plan

- Store one `TrackingEvent` per accepted CSV record. A combined record appears in both histories. Use `inventory_checks` for existing stock histories and counts and `price_checks` for price history. Each scope tests whether its value is present, including `false` and `0` respectively. Require at least one check per event and a nonnegative price when present in PostgreSQL. Check for legacy rows with neither value before validating the new constraint. See [tracking event storage](docs/adr/0001-store-checks-on-tracking-events.md).
- Keep `tracking_events:import` pointed at the bundled CSV by default and accept an optional path, for example `bin/rails 'tracking_events:import[path/to/checks.csv]'`.
- Extend the existing CSV importer with an optional `Price` column. Rows can supply an inventory check, a price check, or one of each.
- Interpret `Price` as a nonnegative USD amount with up to two decimal places. Parse it directly to integer `price_cents` and validate that it fits the column. A blank check value means that check was absent, and zero is a valid price. Reject the entire row if a supplied check value is invalid or both checks are absent.
- Validate headers before writing. Require `Address`, `Product Name`, `Date`, and at least one of `Inventory Present` and `Price`. Reject blank, duplicate, and unrecognized headers. Require `YYYY-MM-DD` dates, exact matches to store addresses and product names, and explicit case-insensitive inventory values `true`/`false`, `t`/`f`, or `1`/`0`.
- Skip invalid rows and report counts by reason with a bounded sample of row numbers. Fail the run for invalid headers or malformed CSV.
- Show dated inventory and price histories on the existing product and store detail pages, with the relevant store or product on each entry. Use Pagy with 50 records per history page and independent page parameters. Preload displayed associations and sort newest first, using record ID to break display ties.

## Tracking event imports

Preserve distinct accepted CSV records, including records with identical values for the same store, product, and calendar date. Treat the file fingerprint and CSV record number together as the source identity when retrying an unchanged file. This guarantee starts with imports made by the revised importer. Use a freshly seeded database to verify a full bundled import and replay.

Stream the CSV, load store and product lookups once, and report missing or ambiguous matches as row validation errors. Bulk insert in batches, starting with 1,000 CSV records per batch. Enforce one progress record per file fingerprint in the database. Lock and check the current progress before writing each batch so two runs of the same file cannot both commit it. Commit the events and progress in the same transaction. A checkpoint finalizes accepted and rejected records through that position.

Assume the input file stays unchanged during a run. On retry, stream forward to the checkpoint and resume writing at the first uncommitted batch. A completed file can return as soon as its fingerprint is recognized. After a partial import, put corrections and any unprocessed records into a new CSV. A full edited copy has a new fingerprint and imports as a separate file.

## Objective one verification

- Use a small CSV with matching stores and products to verify inventory-only, price-only, and combined records. Include a zero price, an out-of-stock check, identical distinct source records, invalid headers, and invalid values. Verify that the scopes, stock counts, and independent pagination show each observation in the appropriate history.
- Verify that an unchanged replay adds zero events. Interrupt a batch after at least one successful commit, then verify a retry yields the same records as a clean run. Verify that two concurrent runs of the same file commit each batch once.
- Compare fresh imports of the full CSV before and after the change in equivalent seeded Compose databases. Record elapsed time, rows per second, peak importer memory, SQL statement counts, and table and index size. Also time the unchanged replay and interrupted-run retry.
- Measure request time, query count, and rows rendered on representative product and store detail pages after import. Add a small price CSV to exercise the new history. Use query plans and timings to decide whether a composite history index is worth its storage and write cost.

## Alert ordering

The importer parses the CSV date into `event_time`, so rows for the same store and product on the same date tie. Define how these ties affect the [consecutive out-of-stock alert](README.md#second-objective-alert-system) before using same-day rows to trigger alerts.
