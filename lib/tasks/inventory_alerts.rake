namespace :inventory_alerts do
  desc "Refresh inventory alerts from tracking history"
  task refresh: :environment do
    InventoryAlerts::Refresh.call
    puts "Inventory alerts refreshed."
  end
end
