# Retail Test Project agent guide

- For Docker startup, Gemfile changes, host PostgreSQL access, or Rails commands inside Compose, follow the [Docker development workflow](README.md#local-development-with-docker-compose).
- Use a test database you can reset when running `bin/ci`. Its seed check runs `db:seed:replant` with `RAILS_ENV=test`.
- Seed stores and products before running `bin/rails tracking_events:import`. The importer matches `Address` to `Store.address` and `Product Name` to `Product.name` and skips unmatched rows.
- Test `TrackingEvents::CsvImporter` with a small CSV and store and product records that match its `Address` and `Product Name` values. The store and product fixtures in `test/fixtures/` are placeholders. Use the bundled million-row `tracking_events.csv` for performance measurements.
- Retry `tracking_events.csv` with the same unchanged file to resume at the first uncommitted batch. Preserve matching records from distinct lines. See [tracking event imports](NOTES.md#tracking-event-imports).
- For the interview submission, record assumptions about the [interview objectives](README.md#objectives) in [NOTES.md](NOTES.md).
