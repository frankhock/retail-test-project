module ApplicationHelper
  def format_price(price_cents)
    number_to_currency(BigDecimal(price_cents) / 100, unit: "$")
  end
end
