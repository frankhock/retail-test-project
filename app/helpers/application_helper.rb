module ApplicationHelper
  def format_event_time(event_time)
    event_time&.strftime("%Y-%m-%d %H:%M")
  end

  def format_price(price_cents)
    number_to_currency(BigDecimal(price_cents) / 100, unit: "$")
  end
end
