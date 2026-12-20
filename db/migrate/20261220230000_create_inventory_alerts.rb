class CreateInventoryAlerts < ActiveRecord::Migration[8.1]
  def change
    create_table :inventory_alerts do |t|
      t.references :store, null: false, foreign_key: true, index: false
      t.references :product, null: false, foreign_key: true
      t.datetime :first_event_time, null: false
      t.datetime :second_event_time, null: false
      t.timestamps

      t.index [:store_id, :product_id, :second_event_time], unique: true,
        name: "index_inventory_alerts_on_store_product_trigger"
      t.index [:second_event_time, :id]
      t.check_constraint "first_event_time < second_event_time",
        name: "inventory_alerts_trigger_times_in_order"
    end
  end
end
