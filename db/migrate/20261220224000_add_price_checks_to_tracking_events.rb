class AddPriceChecksToTrackingEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :tracking_events, :price_cents, :integer

    reversible do |direction|
      direction.up do
        event_id = select_value(<<~SQL)
          SELECT id FROM tracking_events
          WHERE inventory_present IS NULL AND price_cents IS NULL
          LIMIT 1
        SQL
        if event_id
          raise ActiveRecord::MigrationError,
            "Tracking event #{event_id} has neither an inventory nor a price check. Resolve events without checks before retrying."
        end
      end
    end

    add_check_constraint :tracking_events,
      "(inventory_present IS NOT NULL OR price_cents IS NOT NULL) AND (price_cents IS NULL OR price_cents >= 0)",
      name: "tracking_events_valid_checks"
  end
end
