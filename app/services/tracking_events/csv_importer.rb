require "csv"
require "digest/sha2"

module TrackingEvents
  class CsvImporter
    class InvalidCsv < StandardError; end

    REQUIRED_HEADERS = ["Address", "Product Name", "Date", "Inventory Present"].freeze
    INVENTORY_VALUES = {
      "true" => true, "t" => true, "1" => true,
      "false" => false, "f" => false, "0" => false
    }.freeze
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
      rejections = Hash.new { |tallies, reason| tallies[reason] = { count: 0, records: [] } }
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
        committed_record_number = progress.last_record_number
        remaining = csv.each.with_index(2).lazy.drop_while { |_, number| number <= committed_record_number }

        remaining.each_slice(BATCH_SIZE) do |records|
          progress.with_lock(requires_new: true) do
            records = records.drop_while { |_, number| number <= progress.last_record_number }
            next if records.empty?

            events = records.filter_map do |fields, record_number|
              attributes, reason = tracking_event_attributes(headers, fields, store_ids_by_address, product_ids_by_name)
              if reason
                rejection = rejections[reason]
                rejection[:count] += 1
                rejection[:records] << record_number if rejection[:records].size < REJECTION_SAMPLE_LIMIT
              end
              attributes
            end

            TrackingEvent.insert_all!(events, returning: false) if events.any?
            _, last_record_number = records.last
            progress.update!(last_record_number: last_record_number)
            processed_count += records.size
            created_count += events.size
          end
        end

        progress.update!(completed: true)
      end

      Report.new(processed_count, created_count, rejections)
    rescue CSV::MalformedCSVError => error
      report = Report.new(processed_count, created_count, rejections)
      raise InvalidCsv, "Malformed CSV: #{error.message}\n#{report}"
    end

    def validate_headers!(headers)
      named_headers = headers.reject(&:blank?)
      missing = REQUIRED_HEADERS - named_headers
      duplicates = named_headers.tally.select { |_, count| count > 1 }.keys
      unrecognized = named_headers - REQUIRED_HEADERS

      errors = []
      errors << "blank column names" if headers.size != named_headers.size
      errors << "missing #{missing.inspect}" if missing.any?
      errors << "duplicate #{duplicates.inspect}" if duplicates.any?
      errors << "unrecognized #{unrecognized.inspect}" if unrecognized.any?
      raise InvalidCsv, "Invalid CSV headers (#{errors.join(', ')})" if errors.any?
    end

    def tracking_event_attributes(headers, fields, store_ids_by_address, product_ids_by_name)
      return nil, "wrong column count" unless fields.size == headers.size
      return nil, "null byte in field" if fields.any? { |field| field&.include?("\0") }

      row = headers.zip(fields).to_h
      event_time = parse_date(row["Date"])
      return nil, "invalid date" unless event_time

      inventory_present = INVENTORY_VALUES[row["Inventory Present"]&.downcase]
      return nil, "invalid inventory value" if inventory_present.nil?

      address = row["Address"]
      product_name = row["Product Name"]
      return nil, "missing store address" if address.blank?
      return nil, "missing product name" if product_name.blank?

      store_id, reason = catalog_id(store_ids_by_address, address, "store")
      return nil, reason if reason

      product_id, reason = catalog_id(product_ids_by_name, product_name, "product")
      return nil, reason if reason

      [ { store_id: store_id, product_id: product_id, event_time: event_time, inventory_present: inventory_present }, nil ]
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
  end
end
