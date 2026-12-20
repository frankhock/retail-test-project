namespace :tracking_events do
  desc "Import tracking events from a CSV file (defaults to tracking_events.csv)"
  task :import, [:path] => :environment do |_task, args|
    abort 'ERROR: Expected one CSV path. Escape commas in the path as \,' if args.extras.any?

    path = args.to_a.fetch(0) { Rails.root.join("tracking_events.csv") }
    abort "ERROR: CSV file not found: #{path.to_s.inspect}" unless File.file?(path)

    puts "Importing tracking events from #{path}..."
    puts TrackingEvents::CsvImporter.new(path).call
    puts "Done."
  rescue TrackingEvents::CsvImporter::InvalidCsv => error
    abort "ERROR: #{error.message}"
  end
end
