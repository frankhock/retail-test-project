class AlertsController < ApplicationController
  include Pageable

  def index
    @pagy, @alerts = paginate(
      InventoryAlert.includes(:store, product: :brand).order(second_event_time: :desc, id: :desc),
      page_key: "page")
  end

  def show
    @alert = InventoryAlert.find(params[:id])
  end
end
