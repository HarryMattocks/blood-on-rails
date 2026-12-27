module Marshal
  MAJOR_VERSION = 4
  MINOR_VERSION = 8

  def self.load(source, proc = nil, freeze: false) = __load(source, proc, freeze)

  class << self
    alias restore load
  end
end

class Encoding
  def _dump(limit = nil) = name
  def self._load(name) = name
end

# The text of the interpreter's own name errors, as a dump has it.
NameError.__message_class.class_eval do
  def self._load(text) = text
  def _dump(limit) = @__text
end
