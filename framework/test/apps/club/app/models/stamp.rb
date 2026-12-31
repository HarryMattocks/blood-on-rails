# A mark on a ledger entry. It has no times of its own.
class Stamp < ApplicationRecord
  belongs_to :entry

  # Work for later is Rails' to start: a stamp so labelled is Rails' to make.
  after_commit -> { TidyJob.perform_later(id) }, if: -> { label == "later" }

  validates :label, presence: true, uniqueness: { scope: :entry, case_sensitive: false }
  validates :weight, numericality: { only_integer: true, in: 1..9 }
  def heavy? = weight > 2
end
