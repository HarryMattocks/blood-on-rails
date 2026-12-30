class CreateBoards < ActiveRecord::Migration[8.1]
  def change
    create_table :boards do |t|
      t.string :name, null: false
      t.json :layout
      t.date :opened_on
      t.timestamps
    end
  end
end
