class AddPriceHistoryIndexesToTrackingEvents < ActiveRecord::Migration[8.1]
  def change
    add_index :tracking_events, [ :product_id, :event_time, :id ],
      order: { event_time: "DESC NULLS LAST", id: :desc }, where: "price_cents IS NOT NULL",
      name: "index_tracking_events_on_product_price_history"

    add_index :tracking_events, [ :store_id, :event_time, :id ],
      order: { event_time: "DESC NULLS LAST", id: :desc }, where: "price_cents IS NOT NULL",
      name: "index_tracking_events_on_store_price_history"
  end
end
