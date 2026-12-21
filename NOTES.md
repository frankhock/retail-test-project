# Interview submission notes

## Try the solution

On a fresh seed, run the bundled inventory import and the sample price import. Open `/stores/1` for the six price checks, including a zero price, and `/alerts` for the 27,167 inventory alerts. On a database populated by the original importer, run `inventory_alerts:refresh` to backfill alerts. The original importer created no checkpoints, so importing the bundled CSV again would duplicate its events. See the [Compose setup and commands](README.md#local-development-with-docker-compose).

## Price tracking

I kept one `TrackingEvent` per accepted CSV record so a row with both checks can share its store, product, and date. Each check can also stand alone. PostgreSQL requires at least one check and a nonnegative price when present. Prices are stored as integer USD cents, and the history scopes preserve explicit out-of-stock checks and zero prices. See the [storage decision](docs/adr/0001-store-checks-on-tracking-events.md).

The CSV uses `YYYY-MM-DD` dates and matches store addresses and product names exactly. Inventory values are case-insensitive `true`/`false`, `t`/`f`, or `1`/`0`. The optional `Price` field accepts a nonnegative USD decimal with at least one digit before the decimal point and up to two after it, capped at 2,147,483,647 cents. A blank price means no price check. An invalid price rejects the entire row, even if it also contains a valid inventory check.

Rolling back the price migration drops recorded prices. Price-only rows are then left without either check and block a subsequent upgrade. Preserve the price data before downgrading.

## Inventory alerts

The CSV has dates only, and 18,062 store, product, and date combinations include both in-stock and out-of-stock checks. I count each observed timestamp once per store and product. Any in-stock check at that timestamp breaks the streak. The second consecutive out-of-stock observation creates one in-app alert for the product’s brand, even if the observations are days apart. Undated and price-only checks are excluded.

A late check can change which streaks qualify. I reconcile saved alerts against committed history at the end of an inventory import, using the same database query as the manual backfill. Alerts that still qualify keep their IDs, including after a later recovery. An alert is removed if a late check invalidates its streak. The alert pages show the brand, store, product, and triggering observations. See the [alert refresh decision](docs/adr/0002-reconcile-inventory-alerts-at-import-completion.md).

Each refresh scans all dated inventory checks, including committed batches from other imports still in progress. Refreshes run one at a time. The scan and reconciliation took 1.7 seconds for one million checks, which fits this batch workload.

For frequent small imports, a potential optimization is to refresh alerts only for affected store and product pairs, using each pair’s full history.

## Full-scale performance

The full import with synchronous commits and automatic alert reconciliation took **49.8 seconds**. An unchanged replay added zero events and preserved the same alerts. The comparison below used the same asynchronous commit setting for both versions and predates automatic alert refresh.

I loaded the store and product lookups once and inserted batches of 1,000 CSV records. On the detail pages, I paginated each history independently at 50 records and preloaded the displayed associations.

| Measured on the bundled CSV | Original | Revised |
| --- | ---: | ---: |
| Fresh import | 808.8 s | 49.9 s |
| Import SQL calls | 5,000,000 | 5,009 |
| Median product detail request | 645.3 ms | 15.2 ms |
| Median store detail request | 3,792.7 ms | 19.5 ms |

I added partial indexes for price history because the price pages and counts can skip inventory-only rows. I deferred the inventory history indexes because each would add 38.75 MiB to save about 4–7 ms of warm query time across the measured pages. See the [full benchmark results and reproduction steps](docs/performance.md).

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

## Tracking event imports

An unchanged file can resume from its last committed CSV record, while identical values on distinct lines are preserved. Each batch commits its events and checkpoint together, including progress past rejected records. The inventory alert refresh and completion checkpoint also commit together, so an unchanged retry can finish a failed refresh without inserting the saved batches again. In the interrupted million-row test, the retried data matched a clean import.

If restarting the whole file after a failure were acceptable, one transaction could cover the batched inserts and the alert refresh. That would give the file all-or-nothing visibility. The per-batch checkpoints let a retry keep the work already committed and mean some events can be visible before the alerts catch up.

<details>
<summary>Recover or reset imports in development</summary>

Keep the file unchanged throughout the run, including while it is fingerprinted. Each attempt loads the current store and product catalog. A retry produces the same events as a clean run when those matches stay the same across attempts. A completed file returns after fingerprinting, even when supplied under another path. A malformed CSV leaves prior batches committed and discards the unfinished batch. Use the manual alert refresh for an import completed before automatic refresh was added.

Replacing a partial import with a corrected file requires knowing which records before or at the checkpoint were rejected. The report samples at most ten record numbers per reason, and a killed process may leave no report. If you have the full list, read `last_record_number` in `tracking_event_imports` for the original file's SHA-256 hex digest. Record 1 is the header. Import a new CSV with the header, the corrected rejected records, and the records after the checkpoint. Reusing the original file after importing the replacement can duplicate the records after the checkpoint. Editing and reimporting the entire file also changes its fingerprint and repeats previously accepted records. If the full list is unavailable, use the development reset below to start over.

#### Reset tracking events in Docker development

To start both CSV imports over, back up any tracking data you want to keep, then clear the events, import checkpoints, and inventory alerts together. The seeded stores, products, and brands stay available for matching.

```bash
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U retail \
  -d retail_test_project_development \
  -c 'TRUNCATE TABLE public.tracking_event_imports, public.tracking_events, public.inventory_alerts RESTART IDENTITY;'
```

Run the bundled inventory and sample price imports using the [Compose import commands](README.md#local-development-with-docker-compose). On a fresh seed, these files produce 1,000,006 tracking events and two completed import checkpoints.

</details>
