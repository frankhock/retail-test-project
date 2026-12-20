# 04: Paginate inventory and price histories independently

**What to build:** Let users browse stock and price checks independently on the product and store detail pages, with a bounded number of records per request.

**Blocked by:** 03: Import and display price checks

**Status:** ready-for-agent

- [ ] Use Pagy to show up to 50 records per page for each history, with separate page parameters. Navigating one history preserves the page selected in the other.
- [ ] Sort each history newest first, with record ID as a stable display tie-breaker, and preload the associations rendered for each page.
- [ ] Verify that navigating both histories works on product and store detail pages, including histories with enough records for multiple pages and events with tied dates.
