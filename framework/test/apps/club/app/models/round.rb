class Round < ApplicationRecord
  has_many :round_pieces
  has_many :articles, through: :round_pieces
end
