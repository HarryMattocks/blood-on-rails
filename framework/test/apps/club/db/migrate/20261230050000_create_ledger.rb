class CreateLedger < ActiveRecord::Migration[8.1]
  def change
    create_table :entries do |t|
      t.string :title
      t.string :slug
      t.string :code
      t.integer :amount
      t.float :ratio
      t.integer :kind, default: 0, null: false
      t.boolean :done, default: false, null: false
      t.date :day
      t.decimal :price, precision: 8, scale: 2
      t.text :trail
      t.integer :user_id
      t.datetime :seen_at
      t.string :legacy, default: "kept"
      t.timestamps
      t.index %i[kind slug], unique: true
    end
    create_table :stamps do |t|
      t.integer :entry_id, null: false
      t.string :label
      t.integer :weight, default: 1, null: false
    end
    create_table :notes do |t|
      t.integer :entry_id
      t.integer :tally_id
      t.string :about_type
      t.integer :about_id
      t.text :body
      t.timestamps
    end
    # Lists are PostgreSQL's: the pins of the ledger are only kept there.
    if connection.adapter_name.match?(/postg/i)
      create_table :pins do |t|
        t.string :name
        t.string :words, array: true, default: []
        t.bigint :numbers, array: true, default: []
        t.jsonb :extra, default: {}
        t.timestamps
      end
    end
    create_table :tallies do |t|
      t.string :key, null: false
      t.integer :count, default: 0, null: false
      t.string :note
      t.timestamps
      t.index :key, unique: true
    end
  end
end
