# A seat in the hall. In a language of its own a module may say its name another way.
class Seat < Data.define(:row, :name, :notes)
  module Dressed
    def name = dressed(:name) || super
    def notes = (dressed(:notes) if super.any?) || super
    private def dressed(word) = (row == "A" ? "front #{word}" : nil)
  end
  prepend Dressed
end
