# A mark on a ledger entry. It has no times of its own.
class Stamp < ApplicationRecord
  belongs_to :entry

  validates :label, presence: true, uniqueness: { scope: :entry, case_sensitive: false }
  validates :weight, numericality: { only_integer: true, in: 1..9 }
end
