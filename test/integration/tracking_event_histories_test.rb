require "test_helper"

class TrackingEventHistoriesTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    brand = Brand.create!(name: "Test Brand")
    @product = Product.create!(name: "Trail Mix", brand: brand)
    @store = Store.create!(address: "10 Market Street")

    create_tracking_event(event_time: Time.utc(2025, 1, 3), inventory_present: true, price_cents: 999)
    create_tracking_event(event_time: Time.utc(2025, 1, 2), inventory_present: false, price_cents: 1)
    49.times do
      create_tracking_event(event_time: Time.utc(2025, 1, 2), inventory_present: true, price_cents: 250)
    end
  end

  test "product inventory and price histories paginate independently" do
    assert_independent_histories(product_path(@product))
  end

  test "store inventory and price histories paginate independently" do
    assert_independent_histories(store_path(@store))
  end

  test "a product with inventory checks explains its empty price history" do
    product = Product.create!(name: "Oat Bars", brand: @product.brand)
    TrackingEvent.create!(product: product, store: @store, event_time: Time.utc(2025, 1, 4), inventory_present: true)

    get product_path(product)

    assert_response :success
    assert_select "#inventory-checks tbody tr", count: 1
    assert_select "#price-checks p", text: "No price checks yet."
    assert_select "#price-checks table", count: 0
  end

  test "a store with price checks explains its empty inventory history" do
    store = Store.create!(address: "20 Market Street")
    TrackingEvent.create!(product: @product, store: store, event_time: Time.utc(2025, 1, 4), price_cents: 300)

    get store_path(store)

    assert_response :success
    assert_select "#price-checks tbody tr", count: 1
    assert_select "#inventory-checks p", text: "No inventory checks yet."
    assert_select "#inventory-checks table", count: 0
  end

  test "a stale page still shows a history that now fits on one page" do
    other_store = Store.create!(address: "20 Market Street")
    TrackingEvent.create!(product: @product, store: other_store, event_time: Time.utc(2025, 1, 4), price_cents: 300)

    get store_path(other_store), params: { price_page: 2 }

    assert_response :success
    assert_select "#price-checks tbody tr", count: 1 do
      assert_select "td", text: "$3.00"
    end
  end

  private

  def create_tracking_event(event_time:, inventory_present:, price_cents:)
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
