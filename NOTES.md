# Interview submission notes

## Tracking event imports

Assume each data row in `tracking_events.csv` represents a separate observation, including rows with identical values. The CSV has no event ID. For import retries, use the file fingerprint and source row number together to recognize a previously imported row while preserving identical records from distinct lines.
