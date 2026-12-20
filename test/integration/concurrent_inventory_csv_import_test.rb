require "test_helper"
require "digest/sha2"
require "tempfile"

class ConcurrentInventoryCsvImportTest < ActiveSupport::TestCase
  self.fixture_table_names = []
  self.use_transactional_tests = false

  test "two simultaneous imports of the same file commit each batch once" do
    brand = Brand.create!(name: "Concurrent Import Brand")
    product = Product.create!(name: "Concurrent Import Product", brand: brand)
    store = Store.create!(address: "10 Concurrent Import Street")

    Tempfile.create(["concurrent-inventory", ".csv"]) do |file|
      file.write("Address,Product Name,Date,Inventory Present\n")
      file.write("#{store.address},#{product.name},2025-01-02,True\n" * 1_000)
      file.write("#{store.address},#{product.name},2025-01-03,False\n")
      file.flush
      path = file.path
      fingerprint = Digest::SHA256.file(path).hexdigest

      ready = Queue.new
      start = Queue.new
      workers = Array.new(2) do
        Thread.new do
          ready << true
          start.pop
          TrackingEvent.connection_pool.with_connection do
            TrackingEvents::CsvImporter.new(path).call
          end
        end
      end
      workers.size.times { ready.pop }
      workers.size.times { start << true }

      reports = workers.map(&:value)
      assert_equal 1_001, reports.sum(&:created_count)
      assert_equal({ true => 1_000, false => 1 }, product.tracking_events.group(:inventory_present).count)
    ensure
      TrackingEventImport.where(fingerprint: fingerprint).delete_all if fingerprint
    end
  ensure
    if product
      TrackingEvent.where(product: product).delete_all
      product.destroy!
    end
    store&.destroy!
    brand&.destroy!
  end
end
