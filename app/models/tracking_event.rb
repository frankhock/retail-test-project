class TrackingEvent < ApplicationRecord
  belongs_to :product
  belongs_to :store

  scope :inventory_checks, -> { where.not(inventory_present: nil) }
  scope :price_checks, -> { where.not(price_cents: nil) }
end
