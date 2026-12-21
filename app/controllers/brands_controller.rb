class BrandsController < ApplicationController
  def index
    @brands = Brand.all.load
    @product_counts = Product.group(:brand_id).count
  end

  def show
    @brand = Brand.find(params[:id])
    @products = @brand.products.to_a
    @inventory_check_counts = TrackingEvent.inventory_checks.where(product_id: @products.map(&:id)).group(:product_id).count
  end
end

