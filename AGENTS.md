# Retail Test Project agent guide

- For Docker startup, Gemfile changes, host PostgreSQL access, or Rails commands inside Compose, follow the [Docker development workflow](README.md#local-development-with-docker-compose).
- Use a test database you can reset when running `bin/ci`. Its seed check runs `db:seed:replant` with `RAILS_ENV=test`.
- Seed stores and products before running `bin/rails tracking_events:import`. The importer matches `Address` to `Store.address` and `Product Name` to `Product.name`, skips unmatched rows, and appends events on each run.
- Test `TrackingEvents::CsvImporter` with a small CSV and store and product records that match its `Address` and `Product Name` values. The store and product fixtures in `test/fixtures/` are placeholders. Use the bundled million-row `tracking_events.csv` for performance measurements.
- When adding retries for `tracking_events.csv`, identify imported rows by file fingerprint and source row number. The CSV has no event ID and contains identical records on different lines.
- For the interview submission, record assumptions about the [interview objectives](README.md#objectives) in the README or a notes file.
