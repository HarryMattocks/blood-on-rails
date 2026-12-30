# What is pinned to the ledger: words and numbers in lists, which only PostgreSQL keeps as such.
class Pin < ApplicationRecord
  normalizes :words, with: ->(words) { words.uniq }

  validates :name, presence: true
  validates :words, length: { maximum: 4 }

  def colour = extra && extra["colour"]
  def sides = extra.to_h["sides"]
  def spare_words = words.deep_dup << "spare"
  def renamed_to = extra&.dig("changes", "name", 1)
end
