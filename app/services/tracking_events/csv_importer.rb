require "csv"

module TrackingEvents
  class CsvImporter
    class InvalidCsv < StandardError; end

    REQUIRED_HEADERS = ["Address", "Product Name", "Date", "Inventory Present"].freeze
    INVENTORY_VALUES = {
      "true" => true, "t" => true, "1" => true,
      "false" => false, "f" => false, "0" => false
    }.freeze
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
      row_count = 0
      created_count = 0
      rejections = Hash.new { |tallies, reason| tallies[reason] = { count: 0, records: [] } }

      CSV.open(@path, "r:bom|utf-8") do |csv|
        headers = csv.shift || []
        validate_headers!(headers)

        csv.each.with_index(2) do |fields, record_number|
          row_count += 1
          attributes, reason = tracking_event_attributes(headers, fields)

          if reason
            rejection = rejections[reason]
            rejection[:count] += 1
            rejection[:records] << record_number if rejection[:records].size < REJECTION_SAMPLE_LIMIT
            next
          end

          TrackingEvent.create!(attributes)
          created_count += 1
        end
      end

      report = Report.new(row_count, created_count, rejections)
      Rails.logger.info { "[TrackingEvents::CsvImporter] #{report}" }
      report
    rescue CSV::MalformedCSVError => error
      report = Report.new(row_count, created_count, rejections)
      raise InvalidCsv, "Malformed CSV: #{error.message}\n#{report}"
    end

    private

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

    def tracking_event_attributes(headers, fields)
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

      store, reason = find_catalog_record(Store.where(address: address), "store")
      return nil, reason if reason

      product, reason = find_catalog_record(Product.where(name: product_name), "product")
      return nil, reason if reason

      [ { store: store, product: product, event_time: event_time, inventory_present: inventory_present }, nil ]
    end

    def find_catalog_record(scope, label)
      [ scope.sole, nil ]
    rescue ActiveRecord::RecordNotFound
      [ nil, "unknown #{label}" ]
    rescue ActiveRecord::SoleRecordExceeded
      [ nil, "ambiguous #{label}" ]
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
