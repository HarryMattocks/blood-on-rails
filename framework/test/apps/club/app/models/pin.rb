# What is pinned to the ledger: words and numbers in lists, which only PostgreSQL keeps as such.
class Pin < ApplicationRecord
  validates :name, presence: true
  validates :words, length: { maximum: 4 }

  def colour = extra && extra["colour"]
end
