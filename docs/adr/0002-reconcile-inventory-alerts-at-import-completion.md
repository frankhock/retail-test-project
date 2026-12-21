# Reconcile inventory alerts at import completion

CSV batches arrive out of event-time order, and a late check can change which streaks qualify. Reconcile saved alerts against the committed event history once when an inventory CSV finishes, and use the same reconciliation for historical backfill. This avoids scanning overlapping histories after each batch and preserves alert IDs for qualifying triggers.

Serialize reconciliations and commit the import's refresh with its completed checkpoint. A failed refresh leaves committed event batches available and the checkpoint open for retry. A refresh sees every committed batch in its snapshot, including batches from another import that is still running.
