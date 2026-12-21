require "test_helper"
require "rake"

class InventoryAlertsTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    @brand = Brand.create!(name: "Test Brand")
    @product = Product.create!(name: "Trail Mix", brand: @brand)
    @store = Store.create!(address: "10 Market Street")
  end

  test "manual refresh backfills a resolved streak in event-time order" do
    record_check(9, inventory_present: true)
    record_check(6, inventory_present: false, price_cents: 200)
    record_check(4, price_cents: 100)
    record_check(2, inventory_present: false)
    record_check(nil, inventory_present: true)

    refresh_alerts
    get "/alerts"

    assert_response :success
    assert_select "tbody tr", count: 1 do
      assert_alert_evidence
      link = assert_select "a[href^='/alerts/']", count: 1
      get link.first["href"]
    end

    assert_response :success
    assert_alert_evidence
  end

  test "the brand page links to alerts for its own products" do
    other_brand = Brand.create!(name: "Other Brand")
    other_product = Product.create!(name: "Oat Bars", brand: other_brand)
    [2, 6].each do |day|
      record_check(day, inventory_present: false)
      record_check(day, inventory_present: false, product: other_product)
    end
    refresh_alerts

    get brand_path(@brand)
    assert_response :success
    alerts_link = assert_select "a", text: "Inventory Alerts", count: 1
    get alerts_link.first["href"]

    assert_response :success
    assert_select "tbody tr", count: 1 do
      assert_alert_evidence
    end

    get alerts_path

    assert_response :success
    assert_select "tbody tr", count: 2
    assert_select "tbody a", text: "Trail Mix"
    assert_select "tbody a", text: "Oat Bars"
  end

  test "a brand with no qualifying alerts sees an empty list" do
    quiet_brand = Brand.create!(name: "Quiet Brand")
    quiet_product = Product.create!(name: "Oat Bars", brand: quiet_brand)
    record_check(2, inventory_present: false, product: quiet_product)
    [2, 6].each { |day| record_check(day, inventory_present: false) }
    refresh_alerts

    get alerts_path(brand_id: quiet_brand.id)

    assert_response :success
    assert_select "h1", text: "Inventory Alerts for Quiet Brand"
    assert_select "p", text: "No inventory alerts yet."
    assert_select "tbody tr", count: 0
  end

  test "refresh preserves surviving alert URLs and reconciles late checks" do
    record_check(2, inventory_present: false)
    record_check(6, inventory_present: false)

    refresh_alerts
    get "/alerts"
    alert_url = assert_select("tbody a[href^='/alerts/']", count: 1).first["href"]

    refresh_alerts
    get alert_url
    assert_response :success
    assert_select "time", text: "2025-01-02 00:00:00"

    record_check(3, inventory_present: true)
    record_check(4, inventory_present: false)
    refresh_alerts
    get alert_url
    assert_response :success
    assert_select "time", text: "2025-01-04 00:00:00"
    assert_select "time", text: "2025-01-06 00:00:00"

    record_check(4, inventory_present: true)
    refresh_alerts
    get "/alerts"
    assert_response :success
    assert_select "p", text: "No inventory alerts yet."
    get alert_url
    assert_response :not_found
  end

  test "tied inventory checks count once and an in-stock check resets its pair's streak" do
    other_store = Store.create!(address: "20 Market Street")
    other_product = Product.create!(name: "Oat Bars", brand: @brand)

    [1, 1, 2, 3, 4, 5, 7, 8].each { |day| record_check(day, inventory_present: false) }
    [2, 6].each { |day| record_check(day, inventory_present: true) }
    [1, 2].each { |day| record_check(day, inventory_present: false, store: other_store) }
    [2, 3].each { |day| record_check(day, inventory_present: false, product: other_product) }

    refresh_alerts
    get "/alerts"

    assert_response :success
    rows = assert_select "tbody tr", count: 4
    assert_equal [
      ["Test Brand", "10 Market Street", "Trail Mix", "2025-01-07 00:00:00", "2025-01-08 00:00:00"],
      ["Test Brand", "10 Market Street", "Trail Mix", "2025-01-03 00:00:00", "2025-01-04 00:00:00"],
      ["Test Brand", "10 Market Street", "Oat Bars", "2025-01-02 00:00:00", "2025-01-03 00:00:00"],
      ["Test Brand", "20 Market Street", "Trail Mix", "2025-01-01 00:00:00", "2025-01-02 00:00:00"]
    ], rows.map { |row| row.css("td").first(5).map(&:text) }
  end

  test "the index paginates alerts newest first" do
    observations = 153.times.map do |offset|
      { product_id: @product.id, store_id: @store.id, event_time: Time.utc(2025, 1, 1) + offset.days,
        inventory_present: offset % 3 == 2 }
    end
    TrackingEvent.insert_all!(observations)

    refresh_alerts
    get "/alerts"

    assert_response :success
    assert_select "tbody tr", count: 50
    assert_select "tbody tr:first-child time", text: "2025-06-01 00:00:00"
    next_link = assert_select %(nav[aria-label="Inventory alert pages"] a[aria-label="Next"]), count: 1
    get next_link.first["href"]
    assert_response :success
    assert_select "tbody tr", count: 1 do
      assert_select "time", text: "2025-01-02 00:00:00"
    end
  end

  test "the brand filter persists to the next page and alerts open their details" do
    observations = 153.times.map do |offset|
      { product_id: @product.id, store_id: @store.id, event_time: Time.utc(2025, 1, 1) + offset.days,
        inventory_present: offset % 3 == 2 }
    end
    TrackingEvent.insert_all!(observations)
    other_brand = Brand.create!(name: "Other Brand")
    other_product = Product.create!(name: "Oat Bars", brand: other_brand)
    [2, 3].each { |day| record_check(day, inventory_present: false, product: other_product) }
    refresh_alerts

    get alerts_path(brand_id: @brand.id)
    assert_response :success
    assert_select "tbody tr", count: 50
    next_link = assert_select %(nav[aria-label="Inventory alert pages"] a[aria-label="Next"]), count: 1
    get next_link.first["href"]

    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "tbody a", text: "Trail Mix"
    detail_link = assert_select "tbody a", text: "View", count: 1
    get detail_link.first["href"]

    assert_response :success
    assert_select "h1", text: "Inventory Alert"
    assert_select "a", text: "Trail Mix"
    assert_select "time", text: "2025-01-02 00:00:00"
  end

  test "observations within the same second display their distinct timestamps" do
    first_time = Time.utc(2025, 1, 2, 0, 0, 0, 100_000)
    second_time = Time.utc(2025, 1, 2, 0, 0, 0, 200_000)
    [first_time, second_time].each do |event_time|
      TrackingEvent.create!(product: @product, store: @store, event_time:, inventory_present: false)
    end

    refresh_alerts
    get "/alerts"

    assert_response :success
    assert_select "tbody tr", count: 1 do
      assert_select "time", text: "2025-01-02 00:00:00.100000"
      assert_select "time", text: "2025-01-02 00:00:00.200000"
    end
  end

  private

  def record_check(day, inventory_present: nil, price_cents: nil, store: @store, product: @product)
    TrackingEvent.create!(product:, store:, event_time: day && Time.utc(2025, 1, day),
      inventory_present:, price_cents:)
  end

  def refresh_alerts
    Rails.application.load_tasks unless Rake::Task.task_defined?("inventory_alerts:refresh")
    task = Rake::Task["inventory_alerts:refresh"]
    task.reenable
    capture_io { task.invoke }
  end

  def assert_alert_evidence
    assert_select "a", text: "Test Brand"
    assert_select "a", text: "10 Market Street"
    assert_select "a", text: "Trail Mix"
    assert_select "time", text: "2025-01-02 00:00:00"
    assert_select "time", text: "2025-01-06 00:00:00"
  end
end
