class CreateTrackingEventImports < ActiveRecord::Migration[8.1]
  def change
    create_table :tracking_event_imports do |t|
      t.string :fingerprint, null: false
      t.bigint :last_record_number, null: false, default: 1
      t.boolean :completed, null: false, default: false

      t.index :fingerprint, unique: true
    end
  end
end
