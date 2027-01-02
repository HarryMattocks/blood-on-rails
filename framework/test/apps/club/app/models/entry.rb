# A line of the club's ledger. Its callbacks leave a trail in the row, so that their order can be read back.
class Entry < ApplicationRecord
  BANNED = %w[void none].freeze

  # A column of an older ledger: the model does not know it, and the database fills it.
  self.ignored_columns += %w[legacy]

  belongs_to :user, optional: true
  has_many :stamps, dependent: :destroy
  has_one :note, dependent: :nullify
  has_many :remarks, class_name: "Note", as: :about

  enum :kind, %i[income expense transfer], default: :income

  # A column by a name that is chosen when it is asked for.
  def self.shown_column(short) = short ? :slug : :title
  def shown(short) = self[self.class.shown_column(short)].presence

  # What stands for the entry in a list: its receipt as a small picture, an address written into its slug, or nothing.
  def picture
    return receipt.variant(:thumb) if receipt.attached? && receipt.variable?
    slug if slug.to_s.start_with?("c")
  end

  before_validation :make_slug, if: -> { slug.blank? && title.present? }
  before_validation(on: :create) { self.code ||= "E#{title.to_s.size}" }
  after_validation { self.trail = "#{trail}v#{errors.count} " }

  validates :title, presence: true, length: { minimum: 3, maximum: 40 }, exclusion: { in: ->(entry) { BANNED } }
  validates :title, confirmation: true
  validates :slug, format: { with: /\A[a-z0-9-]+\z/, message: "may only hold small letters, digits and dashes" }, uniqueness: { scope: :kind }, allow_blank: true
  validates :code, length: { in: 2..3, too_long: "must be three signs at most" }, on: :update
  validates :amount, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than: 1_000_000 }, allow_nil: true
  validates :price, numericality: { greater_than_or_equal_to: 0, less_than: 1000 }, allow_nil: true
  validates :ratio, numericality: { greater_than: 0, less_than_or_equal_to: 1 }, allow_nil: true
  # (a range of whole numbers asked of a column of fractions)
  validates :ratio, inclusion: { in: 0..1 }, allow_nil: true
  validates :amount, presence: true, if: :expense?
  validates :kind, inclusion: { in: %w[income expense], message: "%{value} is not booked here" }, unless: :done?
  validates :terms, acceptance: true, on: :create
  validate :day_is_not_ahead
  validate { errors.add(:base, "A transfer needs a user") if transfer? && user_id.nil? }

  # Never so here: nothing loads the note before an entry is saved. What it would run is nothing compiled code could.
  before_save :weigh, if: -> { association(:note).loaded? && note.nil? }
  before_save { self.trail = "#{trail}bs " }
  before_create { self.trail = "#{trail}bc " }
  before_update :trace_update
  after_create { update_column(:trail, "#{trail}ac ") }
  after_update { update_column(:trail, "#{trail}au ") }
  after_save :trace_saved
  after_save { update_column(:trail, "#{trail}s2 ") }
  before_destroy { throw :abort if done? }
  # A picture of the receipt, where the club keeps files (not in a lab that was set up before it did). It stands after the
  # callback above: an entry that is done is not destroyed, and its file is not looked for.
  if respond_to?(:has_one_attached)
    has_one_attached :receipt do |file|
      file.variant :thumb, resize_to_limit: [ 100, 100 ]
    end
  end
  after_destroy { Tally.where(key: "gone").update_all("count = count + 1") }
  after_create_commit { update_column(:trail, "#{trail}cc ") }
  after_commit(on: %i[create update]) { update_column(:trail, "#{trail}c2 ") }
  after_update_commit :trace_commit, if: :saved_change_to_amount?
  after_destroy_commit { Tally.where(key: "gone").update_all(note: title) }

  def label = "#{title} (#{kind})"
  # How many entries carry this title, asked of the class the record is of.
  def twins = self.class.where(title: title).count

  private
    def make_slug
      self.slug = title.downcase.strip.tr(" ", "-")
    end

    def day_is_not_ahead
      errors.add(:day, :late) if day && day > Date.new(2030, 1, 1)
    end

    def trace_update
      self.trail = "#{trail}bu#{"(#{title_was})" if title_changed?} "
    end

    def trace_saved
      update_column(:trail, "#{trail}as#{"!" if saved_change_to_title?}#{"+" if previously_new_record?} ")
    end

    def weigh
      self.amount = ObjectSpace.count_objects[:TOTAL]
    end

    def trace_commit
      update_column(:trail, "#{trail}uc ")
    end
end
