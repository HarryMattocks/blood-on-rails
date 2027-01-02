# A ledger entry looked up as a page of the book: the same rows as Entry, found by a friendly id where the house
# uses that gem (CLUB_FRIENDLY=1): its slug, a whole number in a text, or its key.
class Leaf < ApplicationRecord
  self.table_name = "entries"
  self.ignored_columns += %w[legacy]

  if defined?(FriendlyId)
    extend FriendlyId
    friendly_id :title, use: :slugged
  end
end
