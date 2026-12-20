# 01: Validate inventory CSV imports and report rejected rows

**What to build:** Import inventory checks from the bundled CSV or a file supplied by path. Reject invalid input with enough detail to fix it, and show valid checks in the existing stock history.

**Blocked by:** None (can start immediately)

**Status:** in-review

**Pull request:** [#4 · Validate inventory CSV imports](https://github.com/frankhock/retail-test-project/pull/4)

- [x] The existing import task uses the bundled CSV by default and accepts an optional CSV path.
- [x] Validate headers before inserting any Tracking Events. Require `Address`, `Product Name`, `Date`, and `Inventory Present` for this inventory-only slice. Reject blank, duplicate, missing, and unrecognized headers.
- [x] Require valid `YYYY-MM-DD` dates, exact and unambiguous store and product matches, and explicit case-insensitive inventory values `true`/`false`, `t`/`f`, or `1`/`0`. A valid false value appears as an out-of-stock check.
- [x] Skip invalid rows and report counts by reason with a bounded sample of source record numbers. Fail the task when the CSV is malformed or has invalid headers.
- [x] Verify import and stock history with a small CSV and matching store and product records. Cover a valid out-of-stock check, invalid headers, and invalid values.
