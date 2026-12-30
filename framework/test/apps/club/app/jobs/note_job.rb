# Writes down a digest of what it was given (a note is short), so that a test sees the arguments came through the queue as they went in.
class NoteJob < ApplicationJob
  queue_as :notes

  def perform(entry, text, *rest, note: nil, at: 0)
    Note.create!(entry: entry, body: "#{text[0, 7]} #{Digest::SHA256.hexdigest([ text, rest, note, at ].inspect)[0, 16]}")
  end
end
