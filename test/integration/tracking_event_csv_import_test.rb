require "test_helper"
require "digest/sha2"
require "rake"
require "tempfile"
require "tmpdir"

class TrackingEventCsvImportTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    brand = Brand.create!(name: "Test Brand")
    @product = Product.create!(name: "Trail Mix", brand: brand)
    @store = Store.create!(address: "10 Market Street")
  end

  test "stock history includes explicit out-of-stock checks and skips unknown inventory values" do
    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Inventory Present
      10 Market Street,Trail Mix,2025-01-02,FaLsE
      10 Market Street,Trail Mix,2025-01-03,unknown
    CSV
      TrackingEvents::CsvImporter.new(path).call
    end

    get product_path(@product)

    assert_response :success
    assert_select "tbody tr", count: 1 do
      assert_select "td", text: "2025-01-02 00:00"
      assert_select "td", text: "No"
      assert_select "td", text: @store.address
    end
  end

  test "the import task accepts a price-only CSV and stores exact cents" do
    task = import_task
    [2, 3].each do |day|
      TrackingEvent.create!(product: @product, store: @store, event_time: Time.utc(2025, 1, day), inventory_present: false)
    end

    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Price
      10 Market Street,Trail Mix,2025-01-02,0
      10 Market Street,Trail Mix,2025-01-03,12.4
      10 Market Street,Trail Mix,2025-01-04,21474836.47
    CSV
      assert_difference("TrackingEvent.count", 3) do
        output, errors = capture_io { task.invoke(path) }

        assert_empty errors
        assert_includes output, "Rows processed=3 created=3 rejected=0"
      end
    end

    get alerts_path
    assert_select "p", text: "No inventory alerts yet."
    assert_equal [[nil, 0], [nil, 1240], [nil, 2147483647]],
      @product.tracking_events.price_checks.order(:event_time).pluck(:inventory_present, :price_cents)
  end

  test "an inventory import updates the alert pages and a completed replay skips reconciliation" do
    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Inventory Present,Price
      10 Market Street,Trail Mix,2025-01-06,False,3.49
      10 Market Street,Trail Mix,2025-01-02,False,
    CSV
      TrackingEvents::CsvImporter.new(path).call

      get alerts_path
      assert_response :success
      alert_link = assert_select("tbody a[href^='/alerts/']", count: 1).first["href"]
      get alert_link
      assert_response :success
      assert_select "time", text: "2025-01-02 00:00:00"
      assert_select "time", text: "2025-01-06 00:00:00"

      TrackingEvent.create!(product: @product, store: @store, event_time: Time.utc(2025, 1, 4), inventory_present: true)
      assert_equal 0, TrackingEvents::CsvImporter.new(path).call.processed_count

      get alert_link
      assert_response :success
    end
  end

  test "product and store histories show the checks supplied by each CSV record" do
    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Inventory Present,Price
      10 Market Street,Trail Mix,2025-01-02,False," "
      10 Market Street,Trail Mix,2025-01-03," ",0
      10 Market Street,Trail Mix,2025-01-04,True,3.49
      10 Market Street,Trail Mix,2025-01-05,False,-1
      10 Market Street,Trail Mix,2025-01-06,True,1.234
      10 Market Street,Trail Mix,2025-01-07,False,21474836.48
      10 Market Street,Trail Mix,2025-01-08,True,1e2
      10 Market Street,Trail Mix,2025-01-09,unknown,4.99
      10 Market Street,Trail Mix,2025-01-10,," "
    CSV
      assert_difference("TrackingEvent.count", 3) do
        report = TrackingEvents::CsvImporter.new(path).call.to_s

        assert_includes report, "invalid price: 4 (source records: 5, 6, 7, 8)"
        assert_includes report, "invalid inventory value: 1 (source records: 9)"
        assert_includes report, "missing check values: 1 (source records: 10)"
      end
    end

    {
      product_path(@product) => @store.address,
      store_path(@store) => @product.name
    }.each do |path, counterpart|
      get path

      assert_response :success
      assert_select "p", text: /Total Inventory Checks:\s*2/
      inventory_rows = assert_select "#inventory-checks tbody tr", count: 2
      price_rows = assert_select "#price-checks tbody tr", count: 2

      assert_equal [["2025-01-02 00:00", "No", counterpart], ["2025-01-04 00:00", "Yes", counterpart]],
        inventory_rows.map { |row| row.css("td").first(3).map(&:text) }.sort
      assert_equal [["2025-01-03 00:00", "$0.00", counterpart], ["2025-01-04 00:00", "$3.49", counterpart]],
        price_rows.map { |row| row.css("td").map(&:text) }.sort
    end

    {
      products_path => @product.name,
      stores_path => @store.address,
      brand_path(@product.brand) => @product.name
    }.each do |path, name|
      get path

      assert_response :success
      assert_select "tbody tr", text: /#{Regexp.escape(name)}/ do
        assert_select "td", text: "2"
      end
    end
  end

  test "an unchanged file imports once and preserves identical records on distinct lines" do
    contents = <<~CSV
      Address,Product Name,Date,Inventory Present
      10 Market Street,Trail Mix,2025-01-02,False
      10 Market Street,Trail Mix,2025-01-02,False
    CSV

    with_csv(contents) do |path|
      assert_difference("TrackingEvent.count", 2) do
        TrackingEvents::CsvImporter.new(path).call
      end
    end

    with_csv(contents) do |copied_path|
      assert_no_difference("TrackingEvent.count") do
        report = TrackingEvents::CsvImporter.new(copied_path).call
        assert_equal 0, report.processed_count
      end
    end
  end

  test "retry rolls back an interrupted batch and skips committed rejections" do
    contents = <<~CSV
      Address,Product Name,Date,Inventory Present
      10 Market Street,Trail Mix,2025-01-02,False
      10 Market Street,Trail Mix,2025-01-03,False
    CSV
    contents += "10 Market Street,Trail Mix,2025-01-03,invalid\n" * 998 +
      "New Market Street,Trail Mix,2025-01-04,True\n" * 1_000 +
      "10 Market Street,Trail Mix,2025-01-03,True\n" +
      "10 Market Street,Trail Mix,2025-01-04,False\n" +
      "10 Market Street,Trail Mix,2025-01-05,False\n"

    with_csv(contents.gsub("\n", "\r\n")) do |path|
      TrackingEvents::CsvImporter.new(path).call
    end
    clean_events = @product.tracking_events.order(:event_time, :id).pluck(:event_time, :inventory_present)
    assert_equal 5, clean_events.size
    TrackingEvent.where(product: @product).delete_all
    InventoryAlert.where(product: @product).delete_all

    with_csv(contents) do |path|
      connection = TrackingEventImport.lease_connection
      constraint = "interrupt_tracking_event_import"
      fingerprint = connection.quote(Digest::SHA256.file(path).hexdigest)
      connection.add_check_constraint(
        :tracking_event_imports, "fingerprint <> #{fingerprint} OR last_record_number <= 2001", name: constraint
      )
      begin
        assert_difference("TrackingEvent.count", 2) do
          error = assert_raises(ActiveRecord::StatementInvalid) { TrackingEvents::CsvImporter.new(path).call }
          assert_match constraint, error.message
        end
      ensure
        connection.remove_check_constraint(:tracking_event_imports, name: constraint)
      end

      get alerts_path
      assert_select "p", text: "No inventory alerts yet."
      Store.create!(address: "New Market Street")

      assert_difference("TrackingEvent.count", 3) do
        report = TrackingEvents::CsvImporter.new(path).call
        assert_equal 3, report.processed_count
      end
      assert_equal clean_events, @product.tracking_events.order(:event_time, :id).pluck(:event_time, :inventory_present)

      get alerts_path
      assert_select "tbody tr", count: 1 do
        assert_select "time", text: "2025-01-04 00:00:00"
        assert_select "time", text: "2025-01-05 00:00:00"
      end
    end
  end

  test "a failed alert refresh leaves committed events for an unchanged retry" do
    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Inventory Present
      10 Market Street,Trail Mix,2025-01-02,False
      10 Market Street,Trail Mix,2025-01-06,False
    CSV
      connection = InventoryAlert.lease_connection
      constraint = "interrupt_inventory_alert_refresh"
      connection.add_check_constraint(:inventory_alerts, "product_id <> #{@product.id}", name: constraint)
      begin
        assert_difference("TrackingEvent.count", 2) do
          error = assert_raises(ActiveRecord::StatementInvalid) { TrackingEvents::CsvImporter.new(path).call }
          assert_match constraint, error.message
        end
      ensure
        connection.remove_check_constraint(:inventory_alerts, name: constraint)
      end

      get alerts_path
      assert_select "p", text: "No inventory alerts yet."

      assert_no_difference("TrackingEvent.count") do
        assert_equal 0, TrackingEvents::CsvImporter.new(path).call.processed_count
      end

      get alerts_path
      assert_select "tbody tr", count: 1 do
        assert_select "time", text: "2025-01-02 00:00:00"
        assert_select "time", text: "2025-01-06 00:00:00"
      end
    end
  end

  test "a failed completion checkpoint rolls back the alert refresh" do
    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Inventory Present
      10 Market Street,Trail Mix,2025-01-02,False
      10 Market Street,Trail Mix,2025-01-06,False
    CSV
      connection = TrackingEventImport.lease_connection
      fingerprint = connection.quote(Digest::SHA256.file(path).hexdigest)
      connection.add_check_constraint(
        :tracking_event_imports, "fingerprint <> #{fingerprint} OR NOT completed", name: "interrupt_import_completion"
      )

      assert_difference("TrackingEvent.count", 2) do
        error = assert_raises(ActiveRecord::StatementInvalid) { TrackingEvents::CsvImporter.new(path).call }
        assert_match "interrupt_import_completion", error.message
      end

      get alerts_path
      assert_select "p", text: "No inventory alerts yet."
    end
  end

  test "invalid headers fail before any tracking events are inserted" do
    invalid_headers = {
      "Address,Product Name,Date" => /missing.*Inventory Present or Price/i,
      "Address,Product Name,Date,Inventory Present,Date" => /duplicate.*Date/i,
      "Address,Product Name,Date,Price,Price" => /duplicate.*Price/i,
      "Address,Product Name,Date,Inventory Present, " => /blank/i,
      "Address,Product Name,Date,Inventory Present,Extra" => /unrecognized.*Extra/i
    }

    invalid_headers.each do |headers, diagnostic|
      with_csv("#{headers}\n10 Market Street,Trail Mix,2025-01-02,True\n") do |path|
        assert_no_difference("TrackingEvent.count") do
          error = assert_raises(TrackingEvents::CsvImporter::InvalidCsv) do
            TrackingEvents::CsvImporter.new(path).call
          end
          assert_match diagnostic, error.message
        end
      end
    end
  end

  test "only valid rows are imported and the report explains each rejection" do
    2.times do
      Store.create!(address: "20 Market Street")
      Product.create!(name: "Bread", brand: @product.brand)
    end

    contents = <<~CSV
      Date,Inventory Present,Product Name,Address
      2025-01-02,1,Trail Mix,10 Market Street
      2025-1-02,True,Trail Mix,10 Market Street
      2025-02-30,True,Trail Mix,10 Market Street
      2025-01-02,,Trail Mix,10 Market Street
      2025-01-02,True,Trail Mix,20 Market Street
      2025-01-02,True,Bread,10 Market Street
      2025-01-02,True,Trail Mix,Missing Store
      2025-01-02,True,Missing Product,10 Market Street
      2025-01-02,True,Trail Mix
    CSV
    contents += "2025-02-30,True,Trail Mix,10 Market Street\n" * 10

    with_csv(contents) do |path|
      assert_difference("TrackingEvent.count", 1) do
        report = TrackingEvents::CsvImporter.new(path).call.to_s

        assert_includes report, "Rows processed=19 created=1 rejected=18"
        assert_includes report.lines.map(&:chomp),
          "invalid date: 12 (source records: 3, 4, 11, 12, 13, 14, 15, 16, 17, 18)"
        assert_includes report, "missing check values: 1 (source records: 5)"
        assert_includes report, "ambiguous store: 1 (source records: 6)"
        assert_includes report, "ambiguous product: 1 (source records: 7)"
        assert_includes report, "unknown store: 1 (source records: 8)"
        assert_includes report, "unknown product: 1 (source records: 9)"
        assert_includes report, "wrong column count: 1 (source records: 10)"
      end
    end
  end

  test "the import task accepts a CSV path and prints its results" do
    task = import_task
    assert_includes task.arg_names, :path

    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Inventory Present
      10 Market Street,Trail Mix,2025-01-02,T
      10 Market Street,Trail Mix,2025-01-02,invalid
    CSV
      assert_difference("TrackingEvent.count", 1) do
        output, errors = capture_io { task.invoke(path) }

        assert_empty errors
        assert_includes output, "Rows processed=2 created=1 rejected=1"
        assert_includes output, "invalid inventory value: 1 (source records: 3)"
      end
    end
  end

  test "the import task keeps an explicit whitespace-only filename" do
    task = import_task
    original_root = Rails.root

    Dir.mktmpdir do |directory|
      Rails.application.config.root = Pathname.new(directory)
      Dir.chdir(directory) do
        File.write(" ", "Address,Product Name,Date,Inventory Present\n")
        _, arguments = Rake.application.parse_task_string('tracking_events:import[\ ]')

        output, errors = capture_io do
          task.invoke(*arguments)
        rescue SystemExit => error
          flunk "Import failed for an existing whitespace-only filename (exit #{error.status})"
        end

        assert_empty errors
        assert_includes output, "Rows processed=0 created=0 rejected=0"
      end
    end
  ensure
    Rails.application.config.root = original_root
  end

  test "the import task exits with a diagnostic for invalid headers or malformed CSV" do
    task = import_task
    assert_includes task.arg_names, :path

    invalid_files = {
      "Address,Product Name,Date\n" => /Invalid CSV headers.*Inventory Present/i,
      "Address,Product Name,Date,Inventory Present\n10 Market Street,Trail Mix,2025-01-02,\"True\n" => /unclosed quoted field/i
    }

    invalid_files.each do |contents, diagnostic|
      with_csv(contents) do |path|
        assert_no_difference("TrackingEvent.count") do
          task.reenable
          _, errors = capture_io do
            error = assert_raises(SystemExit) { task.invoke(path) }
            assert_equal 1, error.status
          end

          assert_match diagnostic, errors
        end
      end
    end
  end

  test "a null byte in a catalog value rejects the record and later records still import" do
    with_csv(<<~CSV) do |path|
      Address,Product Name,Date,Inventory Present
      10 Market Street,Trail\0 Mix,2025-01-02,True
      10 Market Street,Trail Mix,2025-01-03,True
    CSV
      assert_difference("TrackingEvent.count", 1) do
        report = TrackingEvents::CsvImporter.new(path).call.to_s

        assert_includes report, "null byte in field: 1 (source records: 2)"
        assert_includes report, "Rows processed=2 created=1 rejected=1"
      end
    end
  end

  test "a malformed CSV reports only committed batches before failing" do
    task = import_task
    contents = csv_with_one_full_batch +
      "10 Market Street,Trail Mix,2025-01-04,True\n" +
      "10 Market Street,Trail Mix,2025-01-05,\"True\n"

    with_csv(contents) do |path|
      assert_difference("TrackingEvent.count", 1) do
        _, errors = capture_io do
          error = assert_raises(SystemExit) { task.invoke(path) }
          assert_equal 1, error.status
        end

        assert_includes errors, "Rows processed=1000 created=1 rejected=999"
        assert_includes errors, "invalid inventory value: 999 (source records: 3, 4, 5, 6, 7, 8, 9, 10, 11, 12)"
        assert_match(/unclosed quoted field/i, errors)
      end
    end
  end

  private

  def csv_with_one_full_batch
    "Address,Product Name,Date,Inventory Present\n" +
      "10 Market Street,Trail Mix,2025-01-02,True\n" +
      "10 Market Street,Trail Mix,2025-01-03,invalid\n" * 999
  end

  def import_task
    name = "tracking_events:import"
    Rails.application.load_tasks unless Rake::Task.task_defined?(name)
    Rake::Task[name].tap(&:reenable)
  end

  def with_csv(contents)
    Tempfile.create(["tracking-events", ".csv"]) do |file|
      file.write(contents)
      file.flush
      yield file.path
    end
  end
end
