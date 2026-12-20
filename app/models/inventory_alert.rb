class InventoryAlert < ApplicationRecord
  belongs_to :store
  belongs_to :product

  delegate :brand, to: :product
end
