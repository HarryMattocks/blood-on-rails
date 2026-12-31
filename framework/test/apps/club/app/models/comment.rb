class Comment < ApplicationRecord
  belongs_to :article
  # The article again, as the piece a comment is pinned to: only one that has a title, and it may be given another.
  belongs_to :piece, -> { where.not(title: nil) }, class_name: "Article", foreign_key: :article_id, optional: true

  # Its article; one that was handed over with the comment is not asked for again.
  def article
    return super if article_id.nil? || !association(:article).loaded?
    super
  end

  normalizes :author, with: ->(name) { name.strip }

  validates :author, presence: true
  validates :body, presence: true, length: { maximum: 500 }

  scope :oldest_first, -> { order(:created_at, :id) }
end
