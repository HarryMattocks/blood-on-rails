class Current < ActiveSupport::CurrentAttributes
  attribute :session, :lengths, :visitor
  # What a request is in: calm until it says otherwise (a default, which a new thread has too).
  attribute :mood, default: "calm"
  delegate :user, to: :session, allow_nil: true

  # Who came in, worked out where the session is given (the writer Rails makes, and then more of the app's own).
  def session=(value)
    super(value)

    if value.present?
      self.visitor = session.user&.email_address
    end
  end

  # A word's weight, by a number that may be given by name.
  def weight_of(word, by: 2) = word.size * by

  # What was worked out once in a request is kept for the rest of it.
  def length_of(word)
    kept = (self.lengths ||= {})
    kept.fetch(word) { kept[word] = word.size + kept.size * 100 }
  end
end
