# Interview submission notes

## Objective one data

[Price tracking](README.md#first-objective-price-tracking) treats inventory checks and price checks as independent observations. The bundled CSV contains inventory checks with calendar dates. It has no price column.

All one million data rows match seeded stores and products. They contain 942,449 distinct address, product name, and date combinations. Of those, 55,308 occur more than once and 18,062 contain both in-stock and out-of-stock checks. The file provides no times within a date to order these checks.

## Objective one plan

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

To replace a partial import, read `last_record_number` in `tracking_event_imports` for the original file's SHA-256 hex digest. Record 1 is the header. Put the header, corrected rejected records, and any records after the checkpoint into a new CSV and finish the import with that file. Once the replacement is imported, reusing the original can duplicate the records after its checkpoint. Editing the full file also changes its fingerprint and imports every accepted record again.

## Objective one verification

- Use a small CSV with matching stores and products to verify inventory-only, price-only, and combined records. Include a zero price, an out-of-stock check, identical distinct source records, invalid headers, and invalid values. Verify that the scopes, stock counts, and independent pagination show each observation in the appropriate history.
- Verify that an unchanged replay adds zero events. Interrupt a batch after at least one successful commit, then verify a retry yields the same records as a clean run. Verify that two concurrent runs of the same file commit each batch once.
- Compare fresh imports of the full CSV before and after the change in equivalent seeded Compose databases. Record elapsed time, rows per second, peak importer memory, SQL statement counts, and table and index size. Also time the unchanged replay and interrupted-run retry.
- Measure request time, query count, and rows rendered on representative product and store detail pages after import. Add a small price CSV to exercise the new history. Use query plans and timings to decide whether a composite history index is worth its storage and write cost.

## Alert ordering

The importer parses the CSV date into `event_time`, so rows for the same store and product on the same date tie. Define how these ties affect the [consecutive out-of-stock alert](README.md#second-objective-alert-system) before using same-day rows to trigger alerts.
