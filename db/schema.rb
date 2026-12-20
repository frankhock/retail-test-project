# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_20_230000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "brands", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "inventory_alerts", force: :cascade do |t|
    t.bigint "store_id", null: false
    t.bigint "product_id", null: false
    t.datetime "first_event_time", null: false
    t.datetime "second_event_time", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_id"], name: "index_inventory_alerts_on_product_id"
    t.index ["second_event_time", "id"], name: "index_inventory_alerts_on_second_event_time_and_id"
    t.index ["store_id", "product_id", "second_event_time"], name: "index_inventory_alerts_on_store_product_trigger", unique: true
    t.check_constraint "first_event_time < second_event_time", name: "inventory_alerts_trigger_times_in_order"
  end

  create_table "products", force: :cascade do |t|
    t.string "name"
    t.bigint "brand_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["brand_id"], name: "index_products_on_brand_id"
  end

  create_table "stores", force: :cascade do |t|
    t.string "address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "tracking_event_imports", force: :cascade do |t|
    t.string "fingerprint", null: false
    t.bigint "last_record_number", default: 1, null: false
    t.boolean "completed", default: false, null: false
    t.index ["fingerprint"], name: "index_tracking_event_imports_on_fingerprint", unique: true
  end

  create_table "tracking_events", force: :cascade do |t|
    t.boolean "inventory_present"
    t.bigint "product_id", null: false
    t.bigint "store_id", null: false
    t.datetime "event_time"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "price_cents"
    t.index ["product_id", "event_time", "id"], name: "index_tracking_events_on_product_price_history", order: { event_time: "DESC NULLS LAST", id: :desc }, where: "(price_cents IS NOT NULL)"
    t.index ["product_id"], name: "index_tracking_events_on_product_id"
    t.index ["store_id", "event_time", "id"], name: "index_tracking_events_on_store_price_history", order: { event_time: "DESC NULLS LAST", id: :desc }, where: "(price_cents IS NOT NULL)"
    t.index ["store_id"], name: "index_tracking_events_on_store_id"
    t.check_constraint "(inventory_present IS NOT NULL OR price_cents IS NOT NULL) AND (price_cents IS NULL OR price_cents >= 0)", name: "tracking_events_valid_checks"
  end

  add_foreign_key "inventory_alerts", "products"
  add_foreign_key "inventory_alerts", "stores"
  add_foreign_key "products", "brands"
  add_foreign_key "tracking_events", "products"
  add_foreign_key "tracking_events", "stores"
end
