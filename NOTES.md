# Interview submission notes

## Tracking event imports

Preserve each source row the importer accepts. `tracking_events.csv` records the store address, product name, calendar date, and inventory status. Checks at different times on the same day can have identical values. On retry, use the file fingerprint and source row number together to skip rows already imported from that file.

## Alert ordering

The importer parses the CSV date into `event_time`, so rows for the same store and product on the same date tie. Define how these ties affect the [consecutive out-of-stock alert](README.md#second-objective-alert-system) before using same-day rows to trigger alerts.
