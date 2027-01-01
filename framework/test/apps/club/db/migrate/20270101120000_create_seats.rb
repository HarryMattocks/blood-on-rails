# Seats in the reading room: each row has a lock by version, so that two who read the same seat cannot both write it.
class CreateSeats < ActiveRecord::Migration[8.1]
  def change
    create_table :seats do |t|
      t.string :name, null: false
      t.integer :taken, default: 0, null: false
      t.integer :lock_version, default: 0, null: false
      t.timestamps
    end
  end
end
