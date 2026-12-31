class RoundPiece < ApplicationRecord
  belongs_to :round
  belongs_to :article, optional: true
end
