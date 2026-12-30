# A table of more columns than one word has bits: which of them changed is kept for each all the same.
class Wide < ApplicationRecord
  validates :name, presence: true
end
