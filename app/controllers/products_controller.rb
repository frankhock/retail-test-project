class ProductsController < ApplicationController
  include Pageable

  def index
    @products = Product.all
  end

  def show
    @product = Product.find(params[:id])
    @inventory_pagy, @inventory_checks = paginate(
      @product.tracking_events.inventory_checks.newest_first.includes(:store), page_key: "inventory_page")
    @price_pagy, @price_checks = paginate(
      @product.tracking_events.price_checks.newest_first.includes(:store), page_key: "price_page")
  end
end

