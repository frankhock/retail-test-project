require "test_helper"

class TrackingEventTest < ActiveSupport::TestCase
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
