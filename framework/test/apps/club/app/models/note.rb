class Note < ApplicationRecord
  belongs_to :entry, optional: true
  belongs_to :tally, optional: true, touch: true
  belongs_to :about, polymorphic: true, optional: true

  validates :about, presence: { message: "is not in the club" }, if: -> { about_type.present? }

  attribute :body, default: "nothing yet"

  validates :body, calm: true
  validates :body, length: { maximum: 30 }, absence: { if: -> { entry_id.nil? && tally_id.nil? }, message: "is for an entry or a tally only" }
end
