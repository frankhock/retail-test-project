module TrackingEvents
  class CsvFormat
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

    def initialize(headers)
      @headers = headers
    end

    def header_errors
      named_headers = @headers.reject(&:blank?)
      missing = REQUIRED_HEADERS - named_headers
      duplicates = named_headers.tally.select { |_, count| count > 1 }.keys
      unrecognized = named_headers - REQUIRED_HEADERS - CHECK_HEADERS

      errors = []
      errors << "blank column names" if @headers.size != named_headers.size
      errors << "missing #{missing.inspect}" if missing.any?
      errors << "missing a check column (Inventory Present or Price)" if named_headers.none? { |header| CHECK_HEADERS.include?(header) }
      errors << "duplicate #{duplicates.inspect}" if duplicates.any?
      errors << "unrecognized #{unrecognized.inspect}" if unrecognized.any?
      errors
    end

    def inventory_column?
      @headers.include?(INVENTORY_HEADER)
    end

    def parse_record(fields, store_ids_by_address:, product_ids_by_name:)
      return nil, "wrong column count" unless fields.size == @headers.size
      return nil, "null byte in field" if fields.any? { |field| field&.include?("\0") }

      row = @headers.zip(fields).to_h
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

    private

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
