# Whether a round is open, kept as the word itself: an enum over a column of texts.
class AddStateToRounds < ActiveRecord::Migration[8.1]
  def up
    add_column :rounds, :state, :string, default: "open", null: false
    execute "UPDATE rounds SET state = 'shut' WHERE name IN ('second', 'odd')"
  end

  def down = remove_column(:rounds, :state)
end
