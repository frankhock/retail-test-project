require "csv"
require "digest/sha2"

module TrackingEvents
  class CsvImporter
    class InvalidCsv < StandardError; end

    REQUIRED_HEADERS = ["Address", "Product Name", "Date"].freeze
    INVENTORY_HEADER = "Inventory Present".freeze
    CHECK_HEADERS = [INVENTORY_HEADER, "Price"].freeze
    INVENTORY_VALUES = {
      "0" => false,
      "1" => true,
      "f" => false,
      "false" => false,
      "t" => true,
      "true" => true
    }.freeze
    MAX_PRICE_CENTS = 2_147_483_647
    BATCH_SIZE = 1_000
    REJECTION_SAMPLE_LIMIT = 10

    Report = Data.define(:processed_count, :created_count, :rejections) do
      def to_s
        rejected_count = processed_count - created_count
        lines = ["Rows processed=#{processed_count} created=#{created_count} rejected=#{rejected_count}"]

        rejections.each do |reason, rejection|
          lines << "#{reason}: #{rejection[:count]} (source records: #{rejection[:records].join(', ')})"
        end

        lines.join("\n")
      end
    end

    def initialize(path)
      @path = path
    end

    def call
      report = import
      Rails.logger.info { "[TrackingEvents::CsvImporter] #{report}" }
      report
    end

    private

    def import
      processed_count = 0
      created_count = 0
      rejections = Hash.new do |tallies, reason|
        tallies[reason] = {
          count: 0,
          records: []
        }
      end
      fingerprint = Digest::SHA256.file(@path).hexdigest
      progress = TrackingEventImport.find_by(fingerprint: fingerprint)
      return Report.new(0, 0, rejections) if progress&.completed?

      CSV.open(@path, "r:bom|utf-8") do |csv|
        headers = csv.shift || []
        validate_headers!(headers)

        progress ||= TrackingEventImport.create_or_find_by!(fingerprint: fingerprint)
        next if progress.completed?

        store_ids_by_address = catalog_lookup(Store, :address)
        product_ids_by_name = catalog_lookup(Product, :name)

        batches_after_checkpoint(csv, progress.last_record_number).each do |records|
          committed_count, inserted_count = commit_batch(progress, records) do |fields, record_number|
            attributes, reason = parse_record(headers, fields, store_ids_by_address, product_ids_by_name)
            record_rejection(rejections, reason, record_number) if reason
            attributes
          end

          processed_count += committed_count
          created_count += inserted_count
        end

        complete_import(progress, headers)
      end

      Report.new(processed_count, created_count, rejections)
    rescue CSV::MalformedCSVError => error
      report = Report.new(processed_count, created_count, rejections)
      raise InvalidCsv, "Malformed CSV: #{error.message}\n#{report}"
    end

    def batches_after_checkpoint(csv, checkpoint)
      remaining = csv.each.with_index(2).lazy.drop_while { |_, record_number| record_number <= checkpoint }
      remaining.each_slice(BATCH_SIZE)
    end

    def commit_batch(progress, records, &event_attributes)
      progress.with_lock(requires_new: true) do
        pending_records = records.drop_while { |_, record_number| record_number <= progress.last_record_number }
        next [0, 0] if pending_records.empty?

        events = pending_records.filter_map(&event_attributes)
        TrackingEvent.insert_all!(events, returning: false) if events.any?
        _, last_record_number = pending_records.last
        progress.update!(last_record_number: last_record_number)

        [pending_records.size, events.size]
      end
    end

    def complete_import(progress, headers)
      progress.with_lock(requires_new: true) do
        next if progress.completed?

        InventoryAlerts::Refresh.call if headers.include?(INVENTORY_HEADER)
        progress.update!(completed: true)
      end
    end

    def record_rejection(rejections, reason, record_number)
      rejection = rejections[reason]
      rejection[:count] += 1
      rejection[:records] << record_number if rejection[:records].size < REJECTION_SAMPLE_LIMIT
    end

    def validate_headers!(headers)
      named_headers = headers.reject(&:blank?)
      missing = REQUIRED_HEADERS - named_headers
      duplicates = named_headers.tally.select { |_, count| count > 1 }.keys
      unrecognized = named_headers - REQUIRED_HEADERS - CHECK_HEADERS

      errors = []
      errors << "blank column names" if headers.size != named_headers.size
      errors << "missing #{missing.inspect}" if missing.any?
      errors << "missing a check column (Inventory Present or Price)" if named_headers.none? { |header| CHECK_HEADERS.include?(header) }
      errors << "duplicate #{duplicates.inspect}" if duplicates.any?
      errors << "unrecognized #{unrecognized.inspect}" if unrecognized.any?
      raise InvalidCsv, "Invalid CSV headers (#{errors.join(', ')})" if errors.any?
    end

    def parse_record(headers, fields, store_ids_by_address, product_ids_by_name)
      return nil, "wrong column count" unless fields.size == headers.size
      return nil, "null byte in field" if fields.any? { |field| field&.include?("\0") }

      row = headers.zip(fields).to_h
      event_time = parse_date(row["Date"])
      return nil, "invalid date" unless event_time

      inventory = row[INVENTORY_HEADER]
      inventory_present = INVENTORY_VALUES[inventory&.downcase]
      return nil, "invalid inventory value" if inventory_present.nil? && inventory.present?

      price = row["Price"].presence
      price_cents = parse_price(price) if price
      return nil, "invalid price" if price && price_cents.nil?
      return nil, "missing check values" if inventory_present.nil? && price_cents.nil?

      address = row["Address"]
      product_name = row["Product Name"]
      return nil, "missing store address" if address.blank?
      return nil, "missing product name" if product_name.blank?

      store_id, reason = catalog_id(store_ids_by_address, address, "store")
      return nil, reason if reason

      product_id, reason = catalog_id(product_ids_by_name, product_name, "product")
      return nil, reason if reason

      attributes = {
        event_time: event_time,
        inventory_present: inventory_present,
        price_cents: price_cents,
        product_id: product_id,
        store_id: store_id
      }
      [ attributes, nil ]
    end

    def catalog_lookup(model, field)
      model.pluck(field, :id).each_with_object({}) do |(value, id), lookup|
        lookup[value] = lookup.key?(value) ? nil : id
      end
    end

    def catalog_id(lookup, value, label)
      return nil, "unknown #{label}" unless lookup.key?(value)

      id = lookup[value]
      id ? [ id, nil ] : [ nil, "ambiguous #{label}" ]
    end

    def parse_date(value)
      return unless value&.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      date = Date.iso8601(value, Date::GREGORIAN)
      date if date.year.positive?
    rescue Date::Error
      nil
    end

    def parse_price(value)
      amount = /\A0*(\d{1,8})(?:\.(\d{1,2}))?\z/.match(value)
      return unless amount

      dollars, fraction = amount.captures
      cents = dollars.to_i * 100 + fraction.to_s.ljust(2, "0").to_i
      cents if cents <= MAX_PRICE_CENTS
    end
  end
end
