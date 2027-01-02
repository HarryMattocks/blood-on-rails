# A notice board of the club. Its layout is whatever was drawn: a hash, with lists and hashes in it.
class Board < ApplicationRecord
  scope :open_on, ->(day) { where(opened_on: ..day) }
  scope :with_notices, -> { with_rich_text_notice_and_embeds.order(:id) }

  attr_accessor :seen
  has_rich_text :notice if respond_to?(:has_rich_text)

  # Worked out once for each board, and nil for one without a colour.
  def shade
    return @shade if defined?(@shade)
    @shade = layout&.dig("paint", "colour")&.upcase
  end
  def initial = @initial ||= name.first
  # The notice's words: by its fragment where it has no attachment, else as the rich text gives them.
  def notice_words
    content = notice.body
    text = if content && content.fragment.find_all(ActionText::Attachment.tag_name).empty?
      content.fragment.to_plain_text.dup
    else
      notice.to_plain_text
    end
    text.presence || name
  end
  def columns = Array(layout && layout["columns"])
  def colour = layout&.dig("paint", "colour") || "white"
  def age_on(day) = opened_on ? (day - opened_on).to_i : nil

  # Minutes by day, kept in the layout: what is added is written into a copy of its own.
  def add_minutes(day, before, after)
    days = layout.dup
    add_to(days, day - 1, before)
    add_to(days, day, after)
    days.to_json
  end
  def marked(from, to, steady) = (steady ? from..to : to..to).reduce(0) { |bits, n| bits | (1 << n) }
  def self.numbers(words) = words.map { |w| [ Integer(w, exception: false), Float(w, exception: false), Float(w, exception: false).to_i ] }

  private
    def add_to(days, day, minutes)
      days[day.iso8601] = days[day.iso8601].to_i + minutes if minutes.positive?
    end
end
