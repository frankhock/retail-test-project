require "test_helper"

class TrackingEventHistoriesTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    brand = Brand.create!(name: "Test Brand")
    @product = Product.create!(name: "Trail Mix", brand: brand)
    @store = Store.create!(address: "10 Market Street")

    create_check(Time.utc(2025, 1, 3), true, 999)
    create_check(Time.utc(2025, 1, 2), false, 1)
    49.times { create_check(Time.utc(2025, 1, 2), true, 250) }
  end

  test "product inventory and price histories paginate independently" do
    assert_independent_histories(product_path(@product))
  end

  test "store inventory and price histories paginate independently" do
    assert_independent_histories(store_path(@store))
  end

  private

  def create_check(event_time, inventory_present, price_cents)
    TrackingEvent.create!(product: @product, store: @store, event_time: event_time,
      inventory_present: inventory_present, price_cents: price_cents)
  end

  def assert_independent_histories(path)
    get path
    assert_response :success
    assert_select "#inventory-checks tbody tr", count: 50
    assert_select "#price-checks tbody tr", count: 50
    assert_select "#inventory-checks tbody tr:first-child td:first-child", text: "2025-01-03 00:00"
    assert_select "#price-checks tbody tr:first-child td:nth-child(2)", text: "$9.99"

    follow_history_link("Inventory check pages", "Next")
    assert_select "p", text: /Total Inventory Checks:\s*51/
    assert_select "#inventory-checks tbody tr", count: 1 do
      assert_select "td", text: "No"
    end
    assert_select "#price-checks tbody tr", count: 50

    follow_history_link("Price check pages", "Next")
    assert_select "#inventory-checks tbody tr", count: 1
    assert_select "#price-checks tbody tr", count: 1 do
      assert_select "td", text: "$0.01"
    end

    follow_history_link("Inventory check pages", "Previous")
    assert_select "#inventory-checks tbody tr", count: 50
    assert_select "#price-checks tbody tr", count: 1
  end

  def follow_history_link(history, direction)
    link = assert_select %(nav[aria-label="#{history}"] a[aria-label="#{direction}"]), count: 1
    get link.first["href"]
    assert_response :success
  end
end
