class TrackingEventImport < ApplicationRecord
  # The unique index lets create_or_find_by! recover from concurrent inserts.
  validates :fingerprint, format: { with: /\A[0-9a-f]{64}\z/ }
  validates :last_record_number, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
end
