class String
  def split(by = " ", limit = 0) = __split(by, limit)
  def include?(other) = !__byteindex(other, 0).nil?
  def delete_suffix(other) = end_with?(other) ? byteslice(0, bytesize - other.bytesize) : dup
  def delete_prefix(other) = start_with?(other) ? byteslice(other.bytesize, bytesize) : dup
  def chars = __chars
  def bytes = __bytes
  def upcase = __upcase
  def downcase = __downcase
  def reverse = __reverse
  def concat(*others) = others.reduce(self) { |a, b| a << b }
  def [](from, count = (one = true)) = one ? __sub(from, 1) : __sub(from, count)
end
