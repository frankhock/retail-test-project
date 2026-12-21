require "test_helper"
require "active_record/testing/query_assertions"

class CatalogCountsTest < ActionDispatch::IntegrationTest
  include ActiveRecord::Assertions::QueryAssertions

  self.fixture_table_names = []

  test "catalog pages batch their counts and show zero for missing groups" do
    brand = Brand.create!(name: "Market Goods")
    other_brand = Brand.create!(name: "Orchard Goods")
    empty_brand = Brand.create!(name: "Empty Brand")
    product = Product.create!(name: "Trail Mix", brand:)
    price_only_product = Product.create!(name: "Oat Bars", brand:)
    other_product = Product.create!(name: "Apples", brand: other_brand)
    store = Store.create!(address: "10 Market Street")
    price_only_store = Store.create!(address: "20 Market Street")
    event_time = Time.utc(2025, 1, 2)

    TrackingEvent.create!(product:, store:, event_time:, inventory_present: false)
    TrackingEvent.create!(product:, store:, event_time:, inventory_present: true, price_cents: 250)
    TrackingEvent.create!(product: price_only_product, store: price_only_store, event_time:, price_cents: 0)

    store_rows = {
      store_path(store) => ["10 Market Street", "2"],
      store_path(price_only_store) => ["20 Market Street", "0"]
    }
    assert_catalog_rows root_path, queries: 2, rows: store_rows
    assert_catalog_rows stores_path, queries: 2, rows: store_rows
    assert_catalog_rows products_path, queries: 3, rows: {
      product_path(product) => ["Trail Mix", "Market Goods", "2"],
      product_path(price_only_product) => ["Oat Bars", "Market Goods", "0"],
      product_path(other_product) => ["Apples", "Orchard Goods", "0"]
    }
    assert_catalog_rows brands_path, queries: 2, rows: {
      brand_path(brand) => ["Market Goods", "2"],
      brand_path(other_brand) => ["Orchard Goods", "1"],
      brand_path(empty_brand) => ["Empty Brand", "0"]
    }
    assert_catalog_rows brand_path(brand), queries: 3, rows: {
      product_path(product) => ["Trail Mix", "2"],
      product_path(price_only_product) => ["Oat Bars", "0"]
    }
    assert_select "p", text: /Total Products:\s*2/
  end

  private

  def assert_catalog_rows(path, queries:, rows:)
    ActiveRecord::Base.uncached do
      assert_queries_match(/\ASELECT\b/i, count: queries) { get path }
    end
    assert_response :success
    actual_rows = css_select("tbody tr").to_h do |row|
      [row.at_css("a")["href"], row.css("td")[0...-1].map(&:text)]
    end
    assert_equal rows, actual_rows.slice(*rows.keys)
  end
end
