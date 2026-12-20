class ProductsController < ApplicationController
  def index
    @products = Product.all
  end

  def show
    @product = Product.find(params[:id])
    @inventory_pagy, @inventory_checks = pagy(:offset,
      @product.tracking_events.inventory_checks.newest_first.includes(:store), limit: 50, page_key: "inventory_page")
    @price_pagy, @price_checks = pagy(:offset,
      @product.tracking_events.price_checks.newest_first.includes(:store), limit: 50, page_key: "price_page")
  end
end

