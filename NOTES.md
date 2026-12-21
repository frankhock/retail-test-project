# Interview submission notes

## Price tracking

I kept one `TrackingEvent` per accepted CSV record. Either check can stand alone, and a combined event stores the shared store, product, and date once. Prices are stored as integer USD cents. PostgreSQL requires at least one check per event and rejects negative prices. The history scopes include explicit out-of-stock checks and zero prices. See the [storage decision](docs/adr/0001-store-checks-on-tracking-events.md).

## Inventory alerts

The bundled CSV records checks by date, so the order of same-day readings is unknown. In 18,062 cases, the same store and product had both in-stock and out-of-stock checks on the same date. I group dated inventory checks by store, product, and timestamp, then treat each group as one observation. Any in-stock check in the group breaks the streak. The second consecutive out-of-stock observation creates one in-app alert for the product’s brand, even if the observations are days apart.

My understanding is that the company pays people to film store aisles. I assumed those recordings happen at most once per store per day. I’d confirm that cadence and whether multiple readings can come from the same video. If the upstream pipeline included capture timestamps in the CSV, the importer could order same-day readings by when they were taken.

Each inventory import ends with an alert refresh. Refreshes run one at a time and use all inventory history committed when reconciliation starts, including batches from imports still running. If a late check invalidates a trigger, the refresh removes its alert. Alerts whose triggers still qualify keep their IDs even after stock recovers. See the [alert refresh decision](docs/adr/0002-reconcile-inventory-alerts-at-import-completion.md).

I’d make the refresh incremental by saving the affected store, product, and timestamp combinations with each import batch so they’re available on retry. For each changed timestamp, the refresh would reevaluate that observation and the next two for the same store and product. Each trigger depends on its own observation and the two before it, so a late check can change triggers within that range. I’d keep the full refresh for backfills and repairs.

## Performance

The importer builds store and product lookups once per import and inserts records in batches of up to 1,000. Detail pages preload associations and paginate the two histories independently, with 50 checks per page. Catalog pages fetch counts with grouped queries.

| Metric | Before | After |
| --- | ---: | ---: |
| Million-row import | 808.8 s | 49.9 s |
| Import SQL calls | 5,000,000 | 5,009 |
| Median product detail request | 645.3 ms | 15.2 ms |
| Median store detail request | 3,792.7 ms | 19.5 ms |
| Product catalog database SELECTs | 272 | 3 |

Both imports in the table used asynchronous commits and ran before automatic alert refresh was added. A separate import with synchronous commits and automatic refresh took **49.8 s**, including **1.7 s** for reconciliation. The price history indexes include only rows with a price check. I deferred the inventory history indexes because each would add 38.75 MiB and save about 4–7 ms in warm queries on the detail pages. See the [benchmark methods and full results](docs/performance.md).

## Tracking event imports

Retry with the original, unchanged file. Each batch saves its events and advances the CSV checkpoint in the same transaction. The checkpoint advances past rejected records, and separate records with identical values produce separate events. Replaying a completed import skips writes. In the million-row test, retrying an interrupted import produced the same events as a clean run.

The importer refreshes alerts and marks the import complete in the same transaction. If the refresh fails, a retry resumes from the saved checkpoint. Events from committed batches can appear before their alerts do.

For deduplication across files, I’d ask the upstream pipeline to assign each observation a stable ID and preserve it across exports. A unique index on `(source_system, source_event_id)` would retain one event per source observation, even when different observations have identical readings. A row-content hash would merge those readings. If an existing ID arrives with different values, I’d report the conflict until the source defines how to submit corrections.

<details>
<summary>Recover or reset a development import</summary>

Keep the file unchanged during each attempt. Retries load the current catalog, so keep the matching stores and products stable between attempts. If the importer encounters malformed CSV, earlier batches stay committed. Use the manual alert refresh for imports that finished before automatic refresh was added.

To replace a partial import, use the original file’s SHA-256 hex digest to look up `last_record_number` in `tracking_event_imports`. Record 1 is the header. Build a replacement CSV with the header, corrected versions of rejected records through the checkpoint, and all records after it. Use that replacement for the new import and any retries. Importing the entire edited CSV can duplicate events from batches that already committed. Retrying the original after importing the replacement can also duplicate events.

The report lists up to ten rejected record numbers per reason. An interrupted import may produce no report. If you can’t identify all rejected records through the checkpoint, back up any tracking data you need, then reset the development tables together before rerunning the two bundled imports.

```bash
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U retail \
  -d retail_test_project_development \
  -c 'TRUNCATE TABLE public.tracking_event_imports, public.tracking_events, public.inventory_alerts RESTART IDENTITY;'
```

</details>

## Product catalog

I’d check the existing catalog for missing names and within-brand duplicates, then require a nonblank product name in Rails and PostgreSQL. I’d validate uniqueness within each brand in the model and enforce it with a unique index on `(brand_id, name)`.

All 226 product names in the bundled catalog are distinct across 45 brands. The CSV identifies products by name alone, so the importer would reject a name shared by multiple brands as ambiguous. A stable product identifier, or a brand identifier alongside `Product Name`, would let the importer match those rows.

## Development workflow

I deferred local lint setup to focus on the core features. A shared lint command would give agents faster feedback on Ruby style before review. I’d set it up in four steps.

1. Install Lefthook to manage local Git hooks.
2. Set up RuboCop and record the project’s Ruby style conventions in `.rubocop.yml`.
3. Add a `bin/lint` wrapper for RuboCop and have the Lefthook pre-commit hook call it for changed Ruby files.
4. Update `AGENTS.md` to tell agents to run `bin/lint` whenever they implement a feature.

## Supporting materials

I used the Matt Pocock skills to produce the issue drafts in `.scratch/`, the Markdown files under `docs/` (including the ADRs), and `GLOSSARY.md`. I kept these working documents in the repository and pull request to give reviewers more context for the take-home. On a long-lived project, I’d keep whichever documents the team expects to use and maintain.
