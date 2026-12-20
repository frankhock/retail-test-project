class ProductsController < ApplicationController
  def index
    @products = Product.all
  end

  def show
    @product = Product.find(params[:id])
    @inventory_checks = @product.tracking_events.inventory_checks
    @price_checks = @product.tracking_events.price_checks.includes(:store)
  end
end

