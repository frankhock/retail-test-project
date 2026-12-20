class StoresController < ApplicationController
  include Pageable

  def index
    @stores = Store.all
  end

  def show
    @store = Store.find(params[:id])
    @inventory_pagy, @inventory_checks = paginate(
      @store.tracking_events.inventory_checks.newest_first.includes(product: :brand), page_key: "inventory_page")
    @price_pagy, @price_checks = paginate(
      @store.tracking_events.price_checks.newest_first.includes(:product), page_key: "price_page")
  end
end

