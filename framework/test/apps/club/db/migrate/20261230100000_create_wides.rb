# Seventy columns and more: what a record's changes are kept for must not end at the 64th.
class CreateWides < ActiveRecord::Migration[8.1]
  def change
    create_table :wides do |t|
      t.string :name
      (1..70).each { |i| t.string format("a%02d", i) }
      t.timestamps
    end
  end
end
