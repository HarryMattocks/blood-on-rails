# A notice board of the club. Its layout is whatever was drawn: a hash, with lists and hashes in it.
class Board < ApplicationRecord
  scope :open_on, ->(day) { where(opened_on: ..day) }

  attr_accessor :seen

  # Worked out once for each board, and nil for one without a colour.
  def shade
    return @shade if defined?(@shade)
    @shade = layout&.dig("paint", "colour")&.upcase
  end
  def initial = @initial ||= name.first
  def columns = Array(layout && layout["columns"])
  def colour = layout&.dig("paint", "colour") || "white"
  def age_on(day) = opened_on ? (day - opened_on).to_i : nil
end
