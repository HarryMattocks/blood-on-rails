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

ActiveRecord::Schema[8.1].define(version: 2026_12_30_050000) do
  create_table "articles", force: :cascade do |t|
    t.string "title"
    t.text "body"
    t.integer "status"
    t.boolean "featured"
    t.integer "views"
    t.integer "user_id", null: false
    t.datetime "published_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_articles_on_user_id"
  end

  create_table "boards", force: :cascade do |t|
    t.string "name", null: false
    t.json "layout"
    t.date "opened_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "comments", force: :cascade do |t|
    t.string "author"
    t.text "body"
    t.integer "article_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["article_id"], name: "index_comments_on_article_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  create_table "entries", force: :cascade do |t|
    t.string "title"
    t.string "slug"
    t.string "code"
    t.integer "amount"
    t.float "ratio"
    t.integer "kind", default: 0, null: false
    t.boolean "done", default: false, null: false
    t.date "day"
    t.decimal "price", precision: 8, scale: 2
    t.text "trail"
    t.integer "user_id"
    t.datetime "seen_at"
    t.string "legacy", default: "kept"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "slug"], name: "index_entries_on_kind_and_slug", unique: true
  end

  create_table "notes", force: :cascade do |t|
    t.integer "entry_id"
    t.integer "tally_id"
    t.string "about_type"
    t.integer "about_id"
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "pins", force: :cascade do |t|
    t.string "name"
    t.string "words", default: [], array: true
    t.bigint "numbers", default: [], array: true
    t.jsonb "extra", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "stamps", force: :cascade do |t|
    t.integer "entry_id", null: false
    t.string "label"
    t.integer "weight", default: 1, null: false
  end

  create_table "tallies", force: :cascade do |t|
    t.string "key", null: false
    t.integer "count", default: 0, null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_tallies_on_key", unique: true
  end

  add_foreign_key "articles", "users"
  add_foreign_key "comments", "articles"
  add_foreign_key "sessions", "users"
  # Rails.cache (Solid Cache), in the app's own database here.
  create_table "solid_cache_entries", force: :cascade do |t|
    t.binary "key", limit: 1024, null: false
    t.binary "value", limit: 536870912, null: false
    t.datetime "created_at", null: false
    t.integer "key_hash", limit: 8, null: false
    t.integer "byte_size", limit: 4, null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end
end
