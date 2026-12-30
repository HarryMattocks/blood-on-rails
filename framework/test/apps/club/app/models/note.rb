class Note < ApplicationRecord
  belongs_to :entry, optional: true
  belongs_to :tally, optional: true, touch: true

  attribute :body, default: "nothing yet"

  validates :body, length: { maximum: 30 }, absence: { if: -> { entry_id.nil? && tally_id.nil? }, message: "is for an entry or a tally only" }
end
