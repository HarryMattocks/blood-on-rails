# StringScanner: what is not in src/strscan.blood.
class StringScanner
  class Error < StandardError; end
  Version = "3.0.9".freeze
  Id = "$Id$".freeze

  def self.must_C_version = self

  def clear
    __warning("StringScanner#clear is obsolete; use #terminate instead")
    terminate
  end

  def getbyte
    __warning("StringScanner#getbyte is obsolete; use #get_byte instead")
    get_byte
  end

  def peep(length)
    __warning("StringScanner#peep is obsolete; use #peek instead")
    peek(length)
  end

  def empty?
    __warning("StringScanner#empty? is obsolete; use #eos? instead")
    eos?
  end

  def restsize
    __warning("StringScanner#restsize is obsolete; use #rest_size instead")
    rest_size
  end

  def inspect
    text = begin
      string.b
    rescue ArgumentError
      return "#<#{self.class} (uninitialized)>"
    end
    return "#<#{self.class} fin>" if eos?

    rest = text.byteslice(pos, 5)
    rest << "..." if text.size - pos > 5
    before = "#{"..." if pos > 5}#{text.byteslice([pos - 5, 0].max...pos)}".b.dump + " " if pos > 0
    "#<#{self.class} #{pos}/#{text.size} #{before}@ #{rest.dump}>"
  end

  private

  def __warning(text)
    __caution(text) if $VERBOSE
  end

  def initialize_copy(other)
    raise TypeError, "wrong argument type #{other.class} (expected StringScanner)" unless StringScanner === other

    equal?(other) ? self : __copy_from(other)
  end
end

scanner = StringScanner
Object.__send__(:remove_const, :StringScanner)
RubyVM::FrozenCore.built_in["strscan"] = lambda do
  RubyVM::FrozenCore.__define(:StringScanner, scanner)
  Object.const_set(:ScanError, scanner::Error) unless Object.const_defined?(:ScanError)
end
