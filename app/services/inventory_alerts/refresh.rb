module InventoryAlerts
  class Refresh
    def self.call
      InventoryAlert.with_connection do |connection|
        connection.transaction do
          # Wait for the previous refresh before taking the statement's snapshot.
          connection.execute("LOCK TABLE inventory_alerts IN SHARE ROW EXCLUSIVE MODE")
          # Derive triggers once. The upsert and delete affect disjoint sets of alerts.
          connection.execute(<<~SQL)
            WITH observations AS (
              SELECT store_id, product_id, event_time,
                bool_and(NOT inventory_present) AS out_of_stock
              FROM tracking_events
              WHERE event_time IS NOT NULL AND inventory_present IS NOT NULL
              GROUP BY store_id, product_id, event_time
            ),
            sequenced AS (
              SELECT store_id, product_id, event_time, out_of_stock,
                lag(event_time) OVER history AS previous_time,
                lag(out_of_stock) OVER history AS previous_out_of_stock,
                lag(out_of_stock, 2, false) OVER history AS two_observations_back_out_of_stock
              FROM observations
              WINDOW history AS (PARTITION BY store_id, product_id ORDER BY event_time)
            ),
            triggers AS (
              SELECT store_id, product_id, previous_time AS first_event_time, event_time AS second_event_time
              FROM sequenced
              WHERE out_of_stock AND previous_out_of_stock AND NOT two_observations_back_out_of_stock
            ),
            saved AS (
              INSERT INTO inventory_alerts (
                store_id, product_id, first_event_time, second_event_time, created_at, updated_at
              )
              SELECT store_id, product_id, first_event_time, second_event_time, statement_timestamp(), statement_timestamp()
              FROM triggers
              ON CONFLICT (store_id, product_id, second_event_time) DO UPDATE
                SET first_event_time = EXCLUDED.first_event_time, updated_at = EXCLUDED.updated_at
                WHERE inventory_alerts.first_event_time <> EXCLUDED.first_event_time
            )
            DELETE FROM inventory_alerts AS alerts
            WHERE NOT EXISTS (
              SELECT 1 FROM triggers
              WHERE triggers.store_id = alerts.store_id
                AND triggers.product_id = alerts.product_id
                AND triggers.second_event_time = alerts.second_event_time
            )
          SQL
        end
      end
    end
  end
end
