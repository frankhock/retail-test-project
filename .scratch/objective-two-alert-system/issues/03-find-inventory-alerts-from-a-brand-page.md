# 03: Find inventory alerts from a brand page

**What to build:** From an existing brand page, open a paginated list of Inventory Alerts for that brand's products and follow an alert through to its details.

**Blocked by:** 01: Backfill and browse inventory alerts

**Status:** complete

`bin/ci` passed in isolated Docker Compose with 32 tests and 366 assertions. The focused alert integration suite passed with 8 tests and 96 assertions.

- [x] Add a link on each brand page to the alert index filtered to that brand. Apply the filter through each alert's product, so another brand's alerts stay out of the results.
- [x] Keep the brand filter on pagination links and allow each listed alert to open its existing detail page. Show an empty list for a brand with no qualifying alerts.
- [x] Verify with backfilled alerts for multiple brands that the brand link, pagination, and detail navigation work, and that the unfiltered index still lists alerts across brands.
