# 03: Import and display price checks

**What to build:** Import independent inventory and price checks, including CSV rows that supply both. Show dated prices on the existing product and store detail pages alongside their stock histories.

**Blocked by:** 01: Validate inventory CSV imports and report rejected rows

**Status:** ready-for-agent

- [ ] Accept `Price` as a recognized header and require at least one of `Price` and `Inventory Present`. Support inventory-only, price-only, and combined records through the existing import task.
- [ ] Parse nonnegative USD amounts with up to two decimal places directly to integer cents, within the database column range. Accept zero. Treat blank check values as absent and reject the whole record if both values are absent or a supplied value is invalid.
- [ ] Store one Tracking Event per accepted CSV record. Enforce at least one check per event and nonnegative prices when present in PostgreSQL. Check for legacy records with neither value before validating the new constraint.
- [ ] Scope inventory and price checks by the presence of their respective values. Keep `false` in stock history and zero in price history. A combined record appears in both histories, and price-only records stay out of stock histories and counts.
- [ ] Verify CSV-to-history behavior with matching store and product data, including zero prices, out-of-stock checks, combined records, and invalid supplied prices.
