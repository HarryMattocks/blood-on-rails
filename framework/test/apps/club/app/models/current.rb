class Current < ActiveSupport::CurrentAttributes
  attribute :session, :lengths
  delegate :user, to: :session, allow_nil: true

  # What was worked out once in a request is kept for the rest of it.
  def length_of(word)
    kept = (self.lengths ||= {})
    kept.fetch(word) { kept[word] = word.size + kept.size * 100 }
  end
end
