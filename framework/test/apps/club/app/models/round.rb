class Round < ApplicationRecord
  has_many :round_pieces
  has_many :articles, through: :round_pieces
  # A round made here would be named by a token (none is made by the club's pages): one that is read is left as it is.
  has_secure_token :name
end
