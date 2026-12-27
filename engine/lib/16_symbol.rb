class Symbol
  include Comparable

  def ==(other) = equal?(other)
  def ===(other) = equal?(other)
  def to_sym = self
  def length = name.length
  alias size length
  def empty? = name.empty?
  def encoding = name.encoding
  def <=>(other) = Symbol === other ? name <=> other.name : nil
  def casecmp(other) = Symbol === other ? name.casecmp(other.name) : nil
  def casecmp?(other) = Symbol === other ? name.casecmp?(other.name) : nil
  def =~(other) = to_s =~ other
  def match(...) = to_s.match(...)
  def match?(...) = to_s.match?(...)
  def [](*args) = to_s[*args]
  def slice(*args) = to_s[*args]
  def start_with?(...) = to_s.start_with?(...)
  def end_with?(...) = to_s.end_with?(...)
  def succ = name.succ.to_sym
  alias next succ
  def upcase(...) = name.upcase(...).to_sym
  def downcase(...) = name.downcase(...).to_sym
  def capitalize(...) = name.capitalize(...).to_sym
  def swapcase(...) = name.swapcase(...).to_sym
end
