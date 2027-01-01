class Article < ApplicationRecord
  include Spaced
  # How many to a page, and what the club writes about: each house of the club sets its own where it is served.
  PER_PAGE = Integer(ENV.fetch("CLUB_PER_PAGE", "10"))
  TOPICS = ENV.fetch("CLUB_TOPICS", "news,notes").split(",")

  KEPT = 3.minutes

  belongs_to :user
  # The same user, who must be loaded beforehand.
  belongs_to :strict_author, class_name: "User", foreign_key: :user_id, strict_loading: true
  has_many :comments, dependent: :destroy

  enum :status, %i[draft published archived], default: :draft

  validates :title, presence: true, length: { maximum: 80 }
  validates :body, presence: true, length: { minimum: 10 }

  def self.by_mark(mark) = find_signed(mark.to_s, purpose: :run)
  def self.enum_words = "#{published.count} #{first&.published?}"

  scope :recent, -> { order(created_at: :desc, id: :desc) }
  scope :visible_to, ->(user) { user ? where("status = 1 OR user_id = ?", user.id) : published }

  before_save :stamp_publication

  def self.page(number)
    offset((number - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def reading_minutes
    words = body.split.size
    [ words / 200, 1 ].max
  end

  STAMPS = %w[created updated].freeze
  def stamps = STAMPS.select { self[:"#{_1}_at"] }

  def summary = body.truncate(120)

  def written_by?(someone)
    someone.present? && user_id == someone.id
  end

  def publish!
    update!(status: :published)
  end

  private
    def stamp_publication
      self.published_at ||= Time.current if published?
    end

  # Comments by how many are wanted and whether the newest come first: each asked of the database once.
  def picked_comments(limit, newest: false)
    @picked_comments ||= {}
    @picked_comments[[ limit, newest ]] ||= (newest ? comments.order(id: :desc) : comments.order(:id)).limit(limit).to_a
  end

end
