# 02: Resume interrupted CSV imports from the last committed batch

**What to build:** Stream and bulk import a large CSV. Retrying the same file resumes at the first uncommitted batch. Separate source records still produce separate Tracking Events, even when their values match.

**Blocked by:** 01: Validate inventory CSV imports and report rejected rows

**Status:** in-review

**Pull request:** [#5 · Resume interrupted tracking event CSV imports](https://github.com/frankhock/retail-test-project/pull/5)

- [x] Load store and product lookups once per run and bulk insert in batches, starting with 1,000 CSV records per batch.
- [x] Keep one database-enforced progress record per file fingerprint. Lock and check it before each batch, and commit inserted Tracking Events and the source record checkpoint together. The checkpoint advances past rejected records as well as accepted ones.
- [x] An unchanged replay adds zero Tracking Events. An interrupted run followed by a retry produces the same records as a clean run. Two simultaneous runs of the same file commit each batch once.
- [x] Identical records on distinct source lines each create their own Tracking Event.
- [x] Document when the retry guarantee applies, the assumption that the file stays unchanged during a run, and how to submit corrections or unprocessed records after a partial import.
