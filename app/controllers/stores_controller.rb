class StoresController < ApplicationController
  def index
    @stores = Store.all
  end

  def show
    @store = Store.find(params[:id])
    @inventory_checks = @store.tracking_events.inventory_checks
    @price_checks = @store.tracking_events.price_checks.includes(:product)
  end
end

