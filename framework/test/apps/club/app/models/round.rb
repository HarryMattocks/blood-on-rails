class Round < ApplicationRecord
  # A round may stand in rich text (Action Text's attachable).
  include ActionText::Attachable
  has_many :round_pieces
  has_many :articles, through: :round_pieces
  # Its state is kept as the word itself.
  enum :state, { open: "open", shut: "shut" }
  # A round made here would be named by a token (none is made by the club's pages): one that is read is left as it is.
  has_secure_token :name
end
