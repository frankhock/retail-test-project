class StoresController < ApplicationController
  def index
    @stores = Store.all.load
    @inventory_check_counts = TrackingEvent.inventory_checks.group(:store_id).count
  end

  def show
    @store = Store.find(params[:id])
    @inventory_pagy, @inventory_checks = paginate(
      @store.tracking_events.inventory_checks.newest_first.includes(product: :brand), page_key: "inventory_page")
    @price_pagy, @price_checks = paginate(
      @store.tracking_events.price_checks.newest_first.includes(:product), page_key: "price_page")
  end
end

