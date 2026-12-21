class AlertsController < ApplicationController
  def index
    alerts = InventoryAlert.includes(:store, product: :brand).order(second_event_time: :desc, id: :desc)
    if params.key?(:brand_id)
      @brand = Brand.find(params.expect(:brand_id))
      alerts = alerts.where(product: @brand.products)
    end

    @pagy, @alerts = paginate(alerts, page_key: "page")
  end

  def show
    @alert = InventoryAlert.find(params[:id])
  end
end
