class Comment < ApplicationRecord
  belongs_to :article

  normalizes :author, with: ->(name) { name.strip }

  validates :author, presence: true
  validates :body, presence: true, length: { maximum: 500 }

  scope :oldest_first, -> { order(:created_at, :id) }
end
