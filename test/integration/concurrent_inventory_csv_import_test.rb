require "test_helper"
require "digest/sha2"
require "tempfile"
require "timeout"

class ConcurrentInventoryCsvImportTest < ActiveSupport::TestCase
  self.fixture_table_names = []
  self.use_transactional_tests = false

  test "concurrent imports of the same file commit each batch once and reconcile after a manual refresh" do
    brand = Brand.create!(name: "Concurrent Import Brand")
    product = Product.create!(name: "Concurrent Import Product", brand: brand)
    store = Store.create!(address: "10 Concurrent Import Street")
    [1, 2].each do |day|
      TrackingEvent.create!(product:, store:, event_time: Time.utc(2025, 1, day), inventory_present: false)
    end

    Tempfile.create(["concurrent-inventory", ".csv"]) do |file|
      file.write("Address,Product Name,Date,Inventory Present\n")
      file.write("#{store.address},#{product.name},2025-01-02,True\n" * 1_000)
      file.write("#{store.address},#{product.name},2025-01-03,False\n")
      file.write("#{store.address},#{product.name},2025-01-04,False\n")
      file.flush
      path = file.path
      fingerprint = Digest::SHA256.file(path).hexdigest

      ready = Queue.new
      start = Queue.new
      workers = Array.new(2) do
        Thread.new do
          TrackingEvent.connection_pool.with_connection do |connection|
            ready << connection.select_value("SELECT pg_backend_pid()")
            start.pop
            TrackingEvents::CsvImporter.new(path).call
          end
        end
      end

      connection = TrackingEvent.lease_connection
      connection.transaction do
        # Hold the manual refresh open while the importers commit batches and try to finish.
        InventoryAlerts::Refresh.call
        assert_equal [[Time.utc(2025, 1, 1), Time.utc(2025, 1, 2)]], alert_triggers(product)
        worker_pids = Timeout.timeout(5) { workers.map { ready.pop } }
        start.close
        wait_for_blocked_imports(connection, worker_pids)
        assert_equal 1_004, product.tracking_events.count
      end

      reports = workers.map(&:value)
      assert_equal 1_002, reports.sum(&:created_count)
      assert_equal({ true => 1_000, false => 4 }, product.tracking_events.group(:inventory_present).count)
      assert_equal [[Time.utc(2025, 1, 3), Time.utc(2025, 1, 4)]], alert_triggers(product)
    ensure
      start&.close
      workers&.each { |worker| worker.join if worker.alive? }
      TrackingEventImport.where(fingerprint: fingerprint).delete_all if fingerprint
    end
  ensure
    if product
      InventoryAlert.where(product: product).delete_all
      TrackingEvent.where(product: product).delete_all
      product.destroy!
    end
    store&.destroy!
    brand&.destroy!
  end

  private

  def alert_triggers(product)
    InventoryAlert.uncached { InventoryAlert.where(product:).pluck(:first_event_time, :second_event_time) }
  end

  def wait_for_blocked_imports(connection, worker_pids)
    TrackingEvent.uncached do
      Timeout.timeout(5) do
        loop do
          blocked = worker_pids.all? do |pid|
            connection.select_value("SELECT cardinality(pg_blocking_pids(#{Integer(pid)}))").positive?
          end
          break if blocked

          sleep 0.01
        end
      end
    end
  end
end
