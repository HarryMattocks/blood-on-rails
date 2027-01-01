# What a round is marked with, kept as the JSON text it was written as (json, not jsonb): on PostgreSQL the text
# comes back letter for letter, so whoever writes it must write what Rails writes.
class AddMarksToRounds < ActiveRecord::Migration[8.1]
  def change
    add_column :rounds, :marks, :json
  end
end
