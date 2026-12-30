# Counts by name: one row a name, whoever comes first.
class Tally < ApplicationRecord
  has_many :notes
  has_many :remarks, class_name: "Note", as: :about

  after_initialize :mark_new, if: :new_record?

  validates :key, presence: true, uniqueness: true

  def self.bump(key, by = 1)
    row = find_or_create_by!(key: key) { |t| t.note = "first" }
    row.increment!(:count, by)
    row
  end

  # Something told to the record from outside, for as long as it is held.
  def hint = @hint || "none"

  private
    def mark_new
      self.note ||= "born"
    end
end
