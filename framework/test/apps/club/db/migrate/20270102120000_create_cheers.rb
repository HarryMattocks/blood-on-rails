class CreateCheers < ActiveRecord::Migration[8.1]
  def change
    add_column :seats, :cheers_count, :integer, default: 0, null: false
    create_table :cheers do |t|
      t.references :seat, null: false
      t.string :who, null: false
      t.timestamps
      t.index [ :seat_id, :who ], unique: true
    end
  end
end
