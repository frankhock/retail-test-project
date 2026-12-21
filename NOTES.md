# Interview submission notes

## Try the solution

1. Start with a fresh seeded database using the [Docker Compose setup](README.md#local-development-with-docker-compose). Import the bundled inventory and sample price checks from the repo root.

   ```bash
   docker compose exec web bin/rails tracking_events:import
   docker compose exec web bin/rails 'tracking_events:import[price_checks_store_1.csv]'
   ```

   The imports should create 1,000,006 tracking events and 27,167 alerts.
2. Open [Bagshot Row’s price history](http://localhost:3000/stores/1#price-checks). It shows six price checks, including `$0.00` for Hobbiton Seed Cakes.
3. Open [Inventory Alerts](http://localhost:3000/alerts) and select **View** to see the brand, store, product, and both triggering checks. The **Inventory Alerts** link on a brand page opens its filtered list.

If you already loaded the inventory CSV with the original importer, run `inventory_alerts:refresh` against that history. Replaying the CSV would duplicate those events because the original importer recorded no checkpoints. See the [manual refresh command](README.md#local-development-with-docker-compose).

## Price tracking

I kept one `TrackingEvent` per accepted CSV record so a combined check stores the shared store, product, and date once. Either check can stand alone. PostgreSQL enforces at least one check per event and a nonnegative price when present. Prices use integer USD cents. The history scopes include explicit out-of-stock checks and zero prices. See the [storage decision](docs/adr/0001-store-checks-on-tracking-events.md).

Preserve prices before rolling back the migration. The rollback drops prices, leaving price-only events without a check. Resolve those events before upgrading again.

## Inventory alerts

The CSV supplies dates, and 18,062 store, product, and date combinations contain both stock outcomes. I count each timestamp once per store and product. Any in-stock check at that timestamp breaks the streak. The second consecutive out-of-stock observation creates one in-app alert for the product’s brand, even when the observations are days apart. Only dated inventory checks count.

At the end of each inventory import, a serialized refresh reconciles alerts against all committed inventory history, including committed batches from other imports still running. Late checks can invalidate a trigger and remove its alert. Alerts with qualifying triggers keep their IDs after stock recovers. For frequent small imports, refreshing only affected store and product pairs would reduce the scan while still using each pair’s full history. See the [alert refresh decision](docs/adr/0002-reconcile-inventory-alerts-at-import-completion.md).

## Performance

The importer loads store and product lookups once and inserts batches of 1,000 records. Detail pages preload associations and paginate each history independently at 50 checks. Catalog pages use grouped counts.

| Metric | Before | After |
| --- | ---: | ---: |
| Million-row import | 808.8 s | 49.9 s |
| Import SQL calls | 5,000,000 | 5,009 |
| Median product detail request | 645.3 ms | 15.2 ms |
| Median store detail request | 3,792.7 ms | 19.5 ms |
| Product catalog database SELECTs | 272 | 3 |

Both timed imports in the table used asynchronous commits and predated automatic alert refresh. A separate import with synchronous commits and automatic refresh took **49.8 s**, including **1.7 s** for reconciliation. The price history indexes cover rows with a price check. I deferred the inventory history indexes because each would add 38.75 MiB to save about 4–7 ms of warm query time per detail page. See the [benchmark methods and full results](docs/performance.md).

## Tracking event imports

Retry with the same unchanged file. Each batch commits its events and its CSV record checkpoint together, including progress past rejected records. Identical values on distinct records are preserved. A completed replay skips writes. An interrupted million-row import produced the same events as a clean run after retry.

The alert refresh and completed checkpoint commit together. A failed refresh can be retried without inserting saved batches again. This keeps work from committed batches and allows events to be visible before their alerts catch up.

<details>
<summary>Recover or reset a development import</summary>

Keep the file unchanged throughout each attempt. Retries load the current catalog, so keep the matching store and product records stable between attempts. A malformed CSV leaves earlier batches committed. Use the manual alert refresh for files completed before automatic refresh was added.

To replace a partial import, look up `last_record_number` in `tracking_event_imports` using the original file’s SHA-256 hex digest. Record 1 is the header. Build a replacement CSV with the header, corrected rejections from the committed records, and all records after the checkpoint. Import the replacement and use it for subsequent retries. Replaying the original or submitting the entire edited CSV can duplicate events.

The report samples up to ten rejected record numbers per reason, and an interrupted process may leave no report. If you lack the full list of committed rejections, back up any tracking data you need and reset the development tables together before rerunning the two sample imports.

```bash
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U retail \
  -d retail_test_project_development \
  -c 'TRUNCATE TABLE public.tracking_event_imports, public.tracking_events, public.inventory_alerts RESTART IDENTITY;'
```

</details>
