require "test_helper"

class TrackingEventTest < ActiveSupport::TestCase
  test "check scopes include false inventory and zero prices in their respective histories" do
    inventory_only = tracking_events(:one)
    events = inventory_only.product.tracking_events
    price_only = events.create!(store: inventory_only.store, price_cents: 0)
    combined = events.create!(store: inventory_only.store, inventory_present: true, price_cents: 250)

    assert_equal [inventory_only.id, combined.id].sort, events.inventory_checks.ids.sort
    assert_equal [price_only.id, combined.id].sort, events.price_checks.ids.sort
  end

  test "newest_first sorts tied events by descending ID and puts undated events last" do
    undated = tracking_events(:one)
    events = undated.product.tracking_events
    recent_time = Time.utc(2025, 1, 2)
    earlier_tie = events.create!(store: undated.store, event_time: recent_time, inventory_present: true)
    later_tie = events.create!(store: undated.store, event_time: recent_time, inventory_present: false)
    older = events.create!(store: undated.store, event_time: Time.utc(2025, 1, 1), inventory_present: true)

    assert_equal [later_tie.id, earlier_tie.id, older.id, undated.id], events.newest_first.ids
  end

  test "PostgreSQL rejects events with no check or a negative price" do
    [ { inventory_present: nil, price_cents: nil }, { inventory_present: false, price_cents: -1 } ].each do |checks|
      error = assert_raises(ActiveRecord::StatementInvalid) do
        TrackingEvent.transaction(requires_new: true) do
          TrackingEvent.insert_all!([checks.merge(product_id: products(:one).id, store_id: stores(:one).id)])
        end
      end
      assert_kind_of PG::CheckViolation, error.cause
    end
  end
end
