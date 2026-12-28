# StringIO: blocks, and what IO's own methods are built on. The bytes are in src/strio.blood.
class StringIO
  VERSION = "3.1.1"

  readable = Module.__new do
    def readchar = getc || raise(EOFError, "end of file reached")
    def readbyte = getbyte || raise(EOFError, "end of file reached")

    def readline(...)
      line = gets(...)
      raise EOFError, "end of file reached" if line.nil?

      self.__last_line = line
    end

    def sysread(...)
      got = read(...)
      raise EOFError, "end of file reached" if got.nil?

      got
    end
    alias_method :readpartial, :sysread

    def read_nonblock(length, buffer = (none = true; nil), **opts)
      got = none ? __read(length) : __read(length, buffer)
      raise EOFError, "end of file reached" if got.nil? && opts[:exception] != false

      got
    end

  end

  writable = Module.__new do
    def <<(item)
      write(item)
      self
    end

    def print(*items) = __print_to(self, items)

    def printf(*args)
      return nil if args.empty?

      write(format(*args))
      nil
    end

    def puts(*items) = IO.__puts_to(self, items)
    def syswrite(text) = write(text)
    def write_nonblock(text, **) = write(text)
  end

  readable.set_temporary_name("IO::generic_readable")
  writable.set_temporary_name("IO::generic_writable")
  IO.define_singleton_method(:__readable) { readable }
  include Enumerable
  include readable
  include writable

  class << self
    def new(*args, **opts, &block)
      __rb_warn("#{self}::new() does not take block; use #{self}::open() instead") if block
      super
    end

    def open(...)
      stream = __made(...)
      return stream unless block_given?

      begin
        yield stream
      ensure
        stream.__send__(:__end)
      end
    end

    private

    def __made(*args, **opts, &block)
      stream = __alloc
      stream.__send__(:initialize, *args, **opts, &block)
      stream
    end
  end

  def reopen(*args, **opts)
    return __take(args[0]) if args.size == 1 && opts.empty? && !(String === args[0])

    __begin(*args, **opts)
  end

  def fcntl(*) = raise(NotImplementedError, "fcntl() function is unimplemented on this machine")

  def each(*args, **opts)
    __may_read
    return __to_enum(__called, *args, **opts) unless block_given?

    cut = __cut(*args, **opts)
    while (line = __line(cut)) do yield line end
    self
  end
  alias each_line each

  def each_byte
    return __to_enum(:each_byte) unless block_given?

    while (byte = __byte) do yield byte end
    self
  end

  def each_char
    return __to_enum(:each_char) unless block_given?

    while (char = __char) do yield char end
    self
  end

  def each_codepoint
    return __to_enum(:each_codepoint) unless block_given?

    while (code = __code) do yield code end
    self
  end

  private

  def initialize_copy(other) = __take(other)

  def __take(other)
    unless StringIO === other
      name = other.nil? || other == true || other == false ? other.inspect : other.class
      raise TypeError, "can't convert #{name} into StringIO" unless other.respond_to?(:to_strio, true)

      from = other
      other = from.__send__(:to_strio)
      raise TypeError, "can't convert #{name} to StringIO (#{name}#to_strio gives #{other.class})" unless StringIO === other
    end
    equal?(other) ? self : __share(other)
  end
end

stringio = StringIO
Object.__send__(:remove_const, :StringIO)
RubyVM::FrozenCore.built_in["stringio"] = -> { RubyVM::FrozenCore.__define(:StringIO, stringio) }
