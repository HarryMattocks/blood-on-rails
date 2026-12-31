# Rounds of reading: a round has articles through its pieces. The pieces are written in an order that is not the
# articles' own, one article stands twice in a round, one piece names no article and one names an article that is
# not there: what is loaded beforehand comes in the pieces' order, what is asked of the database comes as it gives it.
class CreateRounds < ActiveRecord::Migration[8.1]
  def up
    create_table :rounds do |t|
      t.string :name, null: false
    end
    create_table :round_pieces do |t|
      t.integer :round_id, null: false
      t.integer :article_id
    end
    add_index :round_pieces, [ :round_id, :article_id ]
    %w[first second empty odd].each { |name| execute "INSERT INTO rounds (name) VALUES (#{quote(name)})" }
    [ [ 1, 9 ], [ 2, 7 ], [ 1, 2 ], [ 4, 3 ], [ 1, 9 ], [ 2, 1 ], [ 1, 5 ], [ 4, nil ], [ 4, 999 ], [ 4, 47 ], [ 2, 46 ] ].each do |round, article|
      execute "INSERT INTO round_pieces (round_id, article_id) VALUES (#{round}, #{article || "NULL"})"
    end
  end

  def down
    drop_table :round_pieces
    drop_table :rounds
  end
end
