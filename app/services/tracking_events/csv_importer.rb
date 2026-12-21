require "csv"
require "digest/sha2"

module TrackingEvents
  class CsvImporter
    class InvalidCsv < StandardError; end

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
        format = CsvFormat.new(csv.shift || [])
        header_errors = format.header_errors
        raise InvalidCsv, "Invalid CSV headers (#{header_errors.join(', ')})" if header_errors.any?

        progress ||= TrackingEventImport.create_or_find_by!(fingerprint: fingerprint)
        next if progress.completed?

        store_ids_by_address = catalog_lookup(Store, :address)
        product_ids_by_name = catalog_lookup(Product, :name)

        batches_after_checkpoint(csv, progress.last_record_number).each do |records|
          committed_count, inserted_count = commit_batch(progress, records) do |fields, record_number|
            attributes, reason = format.parse_record(fields, store_ids_by_address:, product_ids_by_name:)
            record_rejection(rejections, reason, record_number) if reason
            attributes
          end

          processed_count += committed_count
          created_count += inserted_count
        end

        complete_import(progress, refresh_alerts: format.inventory_column?)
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

    def complete_import(progress, refresh_alerts:)
      progress.with_lock(requires_new: true) do
        next if progress.completed?

        InventoryAlerts::Refresh.call if refresh_alerts
        progress.update!(completed: true)
      end
    end

    def record_rejection(rejections, reason, record_number)
      rejection = rejections[reason]
      rejection[:count] += 1
      rejection[:records] << record_number if rejection[:records].size < REJECTION_SAMPLE_LIMIT
    end

    def catalog_lookup(model, field)
      model.pluck(field, :id).each_with_object({}) do |(value, id), lookup|
        lookup[value] = lookup.key?(value) ? nil : id
      end
    end
  end
end
