class StoresController < ApplicationController
  def index
    @stores = Store.all
  end

  def show
    @store = Store.find(params[:id])
    @inventory_pagy, @inventory_checks = pagy(:offset,
      @store.tracking_events.inventory_checks.newest_first.includes(product: :brand), limit: 50, page_key: "inventory_page")
    @price_pagy, @price_checks = pagy(:offset,
      @store.tracking_events.price_checks.newest_first.includes(:product), limit: 50, page_key: "price_page")
  end
end

