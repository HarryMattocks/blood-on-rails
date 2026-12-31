class Current < ActiveSupport::CurrentAttributes
  attribute :session, :lengths
  delegate :user, to: :session, allow_nil: true

  # A word's weight, by a number that may be given by name.
  def weight_of(word, by: 2) = word.size * by

  # What was worked out once in a request is kept for the rest of it.
  def length_of(word)
    kept = (self.lengths ||= {})
    kept.fetch(word) { kept[word] = word.size + kept.size * 100 }
  end
end
