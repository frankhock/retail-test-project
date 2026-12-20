class AddPriceHistoryIndexesToTrackingEvents < ActiveRecord::Migration[8.1]
  def change
    index_options = {
      order: { event_time: "DESC NULLS LAST", id: :desc },
      where: "price_cents IS NOT NULL"
    }

    add_index :tracking_events, [ :product_id, :event_time, :id ],
      name: "index_tracking_events_on_product_price_history", **index_options

    add_index :tracking_events, [ :store_id, :event_time, :id ],
      name: "index_tracking_events_on_store_price_history", **index_options
  end
end
