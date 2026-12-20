# Retail Inventory Tracking System

## Project Overview

This project simulates a simplified retail inventory-tracking system. You are provided with:

- A set of **Stores**
- A set of **Brands**
- A set of **Products**
- A large CSV file containing **1,000,000 tracking events**
- A basic importer that reads the CSV and creates `TrackingEvent` records

Your goal is to improve the system, modify one of its key features, and then add a new feature.

You are encouraged to:
- Refactor existing code
- Introduce new endpoints or views
- Improve performance, clarity, and maintainability

There is no single "correct" solution — but there are many poor ones. We want to see how **you** design and implement a real-world improvement inside a Rails application.

## Setup

This app is a standard Rails 8.1 / Ruby 4.0 project backed by PostgreSQL.

### Local development with Docker Compose

With Docker running, start the development stack from the project root. The command waits for Rails and PostgreSQL to be ready.

```bash
bin/dev --docker
```

Open [http://localhost:3000](http://localhost:3000). Rails prepares and seeds the development database on the first boot. Edit files in your checkout and refresh the page to see changes.

To browse the development database with a local PostgreSQL client, connect to `127.0.0.1` on port `5433`. Use `retail_test_project_development` as the database and `retail` for both the username and password.

If you change the Gemfile, update the lockfile and rebuild the development image.

```bash
docker compose run --rm --no-deps -e BUNDLE_FROZEN=false web bundle lock
bin/dev --docker
```

To import the tracking events, run:

```bash
docker compose exec web bin/rails tracking_events:import
```

To import another CSV, pass a path visible to the `web` container.

```bash
docker compose exec web bin/rails 'tracking_events:import[path/to/checks.csv]'
```

Include `Address`, `Product Name`, and `Date`, plus `Inventory Present`, `Price`, or both. Use plain USD amounts such as `0` or `12.50` in `Price`. Leave a check blank when it was absent. Each record must supply at least one valid check, and an invalid supplied value rejects the entire record.

To add six sample price checks for the Bagshot Row store (ID 1 on a fresh seed), run:

```bash
docker compose exec web bin/rails 'tracking_events:import[price_checks_store_1.csv]'
```

In the quoted task argument, escape commas in the path as `\,`. The task reports skipped records by reason, numbering CSV records starting with the header as record 1. Invalid headers or malformed CSV cause the task to exit with an error. A parsing error reports the results of batches committed by that run.

Retry an interrupted import with the same unchanged file. A replay of a completed file creates zero events. See the [import notes](NOTES.md#tracking-event-imports) for how to submit corrections after a partial import.

To backfill alerts from existing tracking history or reconcile alerts after correcting that history, run:

```bash
docker compose exec web bin/rails inventory_alerts:refresh
```

Open [Inventory Alerts](http://localhost:3000/alerts) to browse the results.

Run the Rails test suite with:
```bash
docker compose exec web bin/rails test
```

Run `docker compose down` to stop the stack. PostgreSQL data persists in a Docker volume.

The Dockerfile also builds a production image with `docker build -t retail-test-project .`.

### Local installation

#### Prerequisites

- **Ruby**: `4.0.9`
- **Rails**: `~> 8.1.4`
- **PostgreSQL**: 13+ recommended

You can use **rbenv**, **rvm**, or **asdf** to install the correct Ruby version.

##### Installing Ruby with rbenv
```bash
# Install Ruby 4.0.9
rbenv install 4.0.9

# Set it locally for this project
rbenv local 4.0.9
```

#### Installation
```bash
# Install dependencies
bundle install

# Set up the database
bin/rails db:create
bin/rails db:migrate
bin/rails db:seed
```

Start the local Rails server with `bin/dev`.

#### Importing Tracking Events

To import the million-row CSV file:
```bash
bin/rails tracking_events:import
```

## Objectives

### First Objective: Price Tracking

Currently, the system only tracks if inventory is present via `TrackingEvent`. We want to add a way to track price. An inventory check and price check are separate and can occur without the other happening.

### Second Objective: Alert System

Build an alert system that creates an alert to the brand if a store has two "no inventory" events in a row for the same product based on event_time. There doesn't need to be a big UI for this—just a basic index and show page like the rest of the app.

#### Implementation plan

1. **Define the sequence.** Group timed inventory checks by store, product, and `event_time`. A timestamp counts as out of stock when every inventory check at that time says so. Any in-stock check breaks the streak. Skip price-only and undated checks. Create one alert at the second timestamp of each streak. See the [objective two assumptions](NOTES.md#objective-two-assumptions).
2. **Store and reconcile alerts.** Save the store, product, and two triggering timestamps. Enforce uniqueness by store, product, and the second timestamp, and use the product's brand as the recipient. Use a set-based PostgreSQL query to group checks and find streaks in event-time order. Insert new alerts, update their evidence when needed, and remove alerts whose triggers no longer qualify. Preserve the IDs of alerts that still qualify.
3. **Refresh at import completion.** Refresh once when a CSV with an `Inventory Present` column finishes. Commit the refresh and the completed checkpoint together so an unchanged retry can recover from a refresh failure. Serialize refreshes and use the same operation for an `inventory_alerts:refresh` task to backfill existing data. Include alerts in the documented development reset. See the [alert refresh decision](docs/adr/0002-reconcile-inventory-alerts-at-import-completion.md).
4. **Add read-only pages.** Add a paginated `/alerts` index and `/alerts/:id` details, with a link from each brand's page to its filtered index. Show the brand, store, product, and triggering observations.
5. **Verify behavior and cost.** Use a small CSV to check ties, price-only checks, streak resets, late corrections, and import retries. Verify brand filtering and alert details. Run the bundled million-row import to check the alert count and measure the cost of the refresh.

### Third Objective: Performance Improvements

Improve the app's overall performance. This can be done as you work on the first and second objectives or after completing them.

## Technology Stack

- **Ruby**: 4.0.9
- **Rails**: 8.1.4
- **Database**: PostgreSQL 13+

## Evaluation Criteria

You will be evaluated on:
- Code quality and organization
- Database design decisions
- Performance optimizations
- Ability to explain your thinking and decision making

Feel free to make reasonable assumptions where requirements are ambiguous—just document them in your code or a separate notes file.

## Time Expectation

This project should take approximately [2 hours] to complete. Focus on demonstrating your problem-solving approach rather than achieving perfection. AI is allowed on this project. 

## Submission

Please submit:
- A link or invite to your Git repository (GitHub, GitLab, etc.)
- A brief README or notes document explaining your key decisions
- Any instructions needed to run your solution
