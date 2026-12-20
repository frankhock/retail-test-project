class TrackingEvent < ApplicationRecord
  belongs_to :product
  belongs_to :store

  scope :inventory_checks, -> { where.not(inventory_present: nil) }
  scope :price_checks, -> { where.not(price_cents: nil) }
  scope :newest_first, -> { order(arel_table[:event_time].desc.nulls_last, id: :desc) }
end
