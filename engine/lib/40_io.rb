# Streams: options, blocks and class methods. Bytes, buffers and waiting are in src/io.blood.
class IO
  class TimeoutError < IOError; end

  module WaitReadable; end
  module WaitWritable; end

  class EAGAINWaitReadable < Errno::EAGAIN
    include WaitReadable
  end

  class EAGAINWaitWritable < Errno::EAGAIN
    include WaitWritable
  end
  EWOULDBLOCKWaitReadable = EAGAINWaitReadable
  EWOULDBLOCKWaitWritable = EAGAINWaitWritable

  class EINPROGRESSWaitReadable < Errno::EINPROGRESS
    include WaitReadable
  end

  class EINPROGRESSWaitWritable < Errno::EINPROGRESS
    include WaitWritable
  end

  include Enumerable

  SEEK_SET = 0
  SEEK_CUR = 1
  SEEK_END = 2
  SEEK_DATA = 3
  SEEK_HOLE = 4
  READABLE = 1
  PRIORITY = 2
  WRITABLE = 4

  # Mode bits, as src/io.blood has them.
  READS__ = 1
  WRITES__ = 2
  BINARY__ = 4
  DUPLEX__ = 32
  KEEPS__ = 65536

  class << self
    def new(*args, **opts, &block)
      __rb_warn("#{self}::new() does not take block; use #{self}::open() instead") if block
      super(*args, **opts)
    end

    def open(*args, **opts)
      io = __new(*args, **opts)
      return io unless block_given?

      __closing(io) { yield io }
    end

    def for_fd(*args, **opts)
      io = __alloc
      io.__send__(:initialize, *args, **opts)
      io
    end

    # Runs a block and closes what it used, unless that is closed by then.
    def __closing(io)
      yield
    ensure
      begin
        io.close if io.respond_to?(:close) && !(io.respond_to?(:closed?) && io.closed?)
      rescue IOError => e
        raise unless e.message == "closed stream"
      end
    end

    # Opens the file that `read`, `foreach` and the like are about.
    def __open_for(path, opts, mode = nil)
      perm = nil
      if opts.empty? then mode ||= File::RDONLY
      elsif !(args = opts[:open_args]).nil?
        args = Errno.__ary(args)
        raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 0..3)" if args.size > 3

        opts = Hash === args.last ? args.last : {}
        args = args[0...-1] if Hash === args.last
        mode, perm = args
      elsif mode then opts = { mode: mode, **opts.reject { |key, value| key == :mode && value.nil? } }
        mode = nil
      end
      path = File.__path(path)
      if equal?(IO) && path.start_with?("|")
        __deprecated("IO process creation with a leading '|' is deprecated and will be removed in Ruby 4.0; use IO.popen instead")
        return popen(path.byteslice(1..), mode || "r", **opts)
      end
      __open_file(path, mode, perm, opts.empty? ? nil : opts)
    end

    def read(path, length = nil, offset = nil, **opts)
      unless offset.nil?
        offset = Integer.__int(offset)
        raise ArgumentError, "negative offset #{offset} given" if offset < 0
      end
      io = __open_for(path, opts) or return
      __closing(io) do
        io.__seek(offset, 0) if offset
        io.read(length)
      end
    end

    def __made(...)
      io = __alloc
      io.__send__(:initialize, ...)
      io
    end

    def binread(path, length = nil, offset = nil)
      offset = Integer.__int(offset) unless offset.nil?
      io = __open_for(path, {}, "rb:ASCII-8BIT") or return
      __closing(io) do
        io.__seek(offset, 0) if offset
        io.read(length)
      end
    end

    def write(path, text, offset = nil, **opts) = __write_file(path, text, offset, opts, false)
    def binwrite(path, text, offset = nil, **opts) = __write_file(path, text, offset, opts, true)

    def __write_file(path, text, offset, opts, binary)
      mode = File::WRONLY | File::CREAT
      mode |= File::TRUNC if offset.nil?
      opts = { mode: mode, **opts } if opts[:mode].nil?
      opts[:mode] = mode if opts[:mode].nil?
      io = __open_for(path, opts) or return
      __closing(io) do
        io.binmode if binary
        io.__seek(offset, 0) unless offset.nil?
        io.write(text)
      end
    end

    def readlines(path, *args, chomp: false, **opts)
      sep, limit, chomp = __line_args(*args, chomp: chomp)
      io = __open_for(path, opts) or return
      __closing(io) do
        raise ArgumentError, "invalid limit: 0 for readlines" if limit == 0

        lines = []
        while (line = io.__line(sep, limit, chomp)) do lines << line end
        lines
      end
    end

    def foreach(path, *args, chomp: (plain = true; false), **opts)
      unless block_given?
        opts = { chomp: chomp, **opts } unless plain
        return __to_enum(:foreach, path, *args, **opts)
      end
      raise ArgumentError, "wrong number of arguments (given #{args.size + 1}, expected 1..3)" if args.size > 2

      sep, limit, chomp = __line_args(*args, chomp: chomp)
      io = __open_for(path, opts) or return
      __closing(io) do
        raise ArgumentError, "invalid limit: 0 for foreach" if limit == 0

        while (line = io.__line(sep, limit, chomp))
          $_ = line
          yield line
        end
        $_ = nil
      end
      nil
    end

    def pipe(ext = nil, int = nil, **opts)
      reader, writer = __pipe
      reader = __made(reader, File::RDONLY)
      writer = __made(writer, File::WRONLY)
      begin
        reader.__pipe_encoding(ext, int, opts)
        writer.sync = true
        if opts[:binmode]
          raise ArgumentError, "both textmode and binmode specified" if opts[:textmode]

          if ext.nil?
            reader.binmode
            writer.binmode
          else
            reader.__binary
            writer.__binary
          end
        end
      rescue Exception
        reader.close
        writer.close
        raise
      end
      return [reader, writer] unless block_given?

      begin
        yield [reader, writer]
      ensure
        reader.close unless reader.closed?
        writer.close unless writer.closed?
      end
    end

    def select(read, write = (upto = 1; nil), except = (upto ||= 2; nil), timeout = (upto ||= 3; nil))
      if (scheduler = Fiber.current_scheduler) && scheduler.respond_to?(:io_select, true)
        return scheduler.__send__(:io_select, *[read, write, except, timeout].first(upto || 4))
      end

      limit = __interval(timeout)
      lists = [read, write, except].map do |list|
        raise TypeError, "wrong argument type #{Errno.__type(list)} (expected Array)" unless list.nil? || Array === list

        (list || []).map { |item| [item, __want(item)] }
      end
      waits = []
      ready = false
      lists[0].each do |_, io|
        waits << io.fileno << 1
        ready = true if io.__buffered > 0
      end
      lists[1].each { |_, io| waits << io.__out.fileno << 4 }
      lists[2].each { |_, io| waits << io.fileno << 2 }
      got = __poll(waits, ready ? 0 : limit)
      return nil if !ready && got.all?(0)

      at = -1
      reads = lists[0].select { |_, io| got[at += 1] & 25 != 0 || io.__buffered > 0 }
      writes = lists[1].select { got[at += 1] & 12 != 0 }
      excepts = lists[2].select { got[at += 1] & 2 != 0 }
      [reads, writes, excepts].map { |list| list.map(&:first) }
    end

    # A time in seconds as nanoseconds, nil for no limit.
    def __interval(time)
      case time
      when nil then return nil
      when Integer
        raise RangeError, "bignum too big to convert into `long'" if time >= 1 << 63

        ns = time * 1_000_000_000
      when Float
        raise RangeError, "#{time.nan? ? "NaN" : time.infinite? ? "Inf" : "%f" % time} out of Time range" unless time < 2.0**63
        raise ArgumentError, "time interval must not be negative" if time < 0

        ns = (time * 1_000_000_000).to_i
      when Numeric, ->(t) { t.respond_to?(:divmod) }
        whole, part = time.divmod(1)
        ns = whole.to_int * 1_000_000_000 + (part * 1_000_000_000).to_i
      else raise TypeError, "can't convert #{time.class} into time interval"
      end
      raise ArgumentError, "time interval must not be negative" if ns < 0

      ns < 1 << 62 ? ns : 1 << 62
    end
  end

  def initialize_copy(other)
    other = IO.__want(other)
    return self if equal?(other)

    __copy_from(other)
    tied = other.__out
    @__tied = other.equal?(tied) ? nil : tied.dup
    self
  end

  # The end of a two-way stream that is written to.
  def __out = @__tied || self
  def to_io = self

  def __pipe_encoding(ext, int, opts)
    set_encoding(ext, int, **opts) unless ext.nil? && int.nil? && opts.empty?
  end

  # ---------- writing ----------

  def <<(item)
    write(item)
    self
  end

  def print(*items)
    __print_to(self, items)
  end

  def printf(*args)
    return nil if args.empty?

    write(format(*args))
    nil
  end

  def putc(item)
    write(String === item ? item[0, 1] : (Integer.__int(item) & 255).chr)
    item
  end

  def syswrite(text) = __syswrite(text, false)

  def write_nonblock(text, exception: true)
    raise ArgumentError, "expected true or false as exception: #{exception.inspect}" unless exception == true || exception == false

    count = __syswrite(text, true)
    return count if count
    raise EAGAINWaitWritable, "write would block" if exception

    :wait_writable
  end

  def fsync = __fsync(false)
  def fdatasync = __fsync(true)

  # ---------- reading ----------

  def readpartial(length, buffer = nil) = __partial(length, buffer, 0) || (raise EOFError, "end of file reached" unless length == 0)

  def sysread(length, buffer = nil) = __partial(length, buffer, 2) || raise(EOFError, "end of file reached")

  def read_nonblock(length, buffer = nil, exception: true)
    raise ArgumentError, "expected true or false as exception: #{exception.inspect}" unless exception == true || exception == false

    got = __partial(length, buffer, 1)
    return got if got
    raise got.nil? ? EOFError.__new("end of file reached") : EAGAINWaitReadable.__new("read would block") if exception

    got.nil? ? nil : :wait_readable
  end

  def readbyte = getbyte || raise(EOFError, "end of file reached")
  def readchar = getc || raise(EOFError, "end of file reached")

  def each_line(*args, **opts)
    return __to_enum(:each_line, *args, **opts) unless block_given?

    sep, limit, chomp = IO.__line_args(*args, **opts)
    raise ArgumentError, "invalid limit: 0 for each_line" if limit == 0

    while (line = __line(sep, limit, chomp)) do yield line end
    self
  end
  alias each each_line

  def each_byte
    return __to_enum(:each_byte) unless block_given?

    __may(1)
    while (byte = getbyte) do yield byte end
    self
  end

  def each_char
    return __to_enum(:each_char) unless block_given?

    __may(1)
    while (char = getc) do yield char end
    self
  end

  def each_codepoint
    return __to_enum(:each_codepoint) unless block_given?

    __may(1)
    while (code = __codepoint) do yield code end
    self
  end

  # ---------- position ----------

  WHENCE__ = { SET: 0, CUR: 1, END: 2, DATA: 3, HOLE: 4 }.freeze

  def __whence(from) = Symbol === from ? WHENCE__[from] || raise(ArgumentError, "unknown whence: #{from}") : Integer.__int(from)
  def seek(offset, from = SEEK_SET) = __seek(offset, __whence(from))
  def sysseek(offset, from = SEEK_SET) = __sysseek(offset, __whence(from))

  # ---------- closing ----------

  def close
    raise IOError, "uninitialized stream" unless __made?

    pid = __pid
    __close
    Process.__wait_for(pid) if pid && pid != 0
    nil
  end

  # At the end of a popen with a block. A thread that is being killed does not wait for the program.
  def __close_pipe
    return if closed?

    pid = __pid
    __close
    Process.__wait_for(pid, Thread.current.__ending? ? 1 : 0) if pid && pid != 0
  end

  def close_read
    return nil if __descriptor < 0

    if __kind == 2
      __shutdown(0)
      return __mode(0, READS__) & WRITES__ == 0 ? close : nil
    end
    unless equal?(out = __out)
      __take_file(out)
      @__tied = nil
      out.__close
      return nil
    end
    raise IOError, "closing non-duplex IO for reading" if __mode(0, 0) & (DUPLEX__ | WRITES__) == WRITES__

    close
  end

  def close_write
    out = __out
    return nil if out.__descriptor < 0

    if out.__kind == 2
      out.flush
      out.__shutdown(1)
      return out.__mode(0, WRITES__) & READS__ == 0 ? out.close : nil
    end
    raise IOError, "closing non-duplex IO for writing" if out.__mode(0, 0) & (DUPLEX__ | READS__) == READS__

    @__tied = nil unless equal?(out)
    out.close
    nil
  end

  def autoclose?
    fileno
    __mode(0, 0) & KEEPS__ == 0
  end

  def autoclose=(value)
    fileno
    value ? __mode(0, KEEPS__) : __mode(KEEPS__, 0)
  end

  def reopen(other, mode = (one = true; nil), **opts)
    if one && (io = IO.try_convert(other))
      return __reopen_io(io)
    end

    __reopen_path(other, mode, opts.empty? ? nil : opts)
  end

  # ---------- waiting ----------

  def timeout = @__timeout

  def timeout=(seconds)
    self.__limit = seconds ? IO.__interval(seconds) : nil
    @__timeout = seconds
  end

  def __await(events, timeout)
    scheduler = Fiber.current_scheduler
    got = scheduler ? scheduler.io_wait(self, events, timeout) : __wait(events, IO.__interval(timeout))
    return nil unless got

    got & events != 0 && got
  end

  def wait_readable(timeout = nil)
    __may(1)
    return true if __buffered > 0

    (got = __await(READABLE, timeout)) ? self : got
  end

  def wait_priority(timeout = nil)
    __may(1)
    return true if __buffered > 0

    (got = __await(PRIORITY, timeout)) ? self : got
  end

  def wait_writable(timeout = nil)
    __may(2)
    (got = __out.__await(WRITABLE, timeout)) ? self : got
  end

  WAITS__ = {
    r: 1, read: 1, readable: 1, w: 4, write: 4, writable: 4, rw: 5, read_write: 5, readable_writable: 5
  }.freeze

  def wait(*args)
    if args.size == 2 && args.none?(Symbol)
      events = Integer.__int(args[0])
      raise ArgumentError, "Events must be positive integer!" if events <= 0

      return READABLE if events & READABLE != 0 && __buffered > 0

      return __await(events, args[1])
    end
    events = 0
    timeout = nil
    given = false
    args.each do |arg|
      if Symbol === arg then events |= WAITS__[arg] || raise(ArgumentError, "unsupported mode: #{arg}")
      else
        raise ArgumentError, "timeout given more than once" if given

        given = true
        IO.__interval(timeout = arg)
      end
    end
    events = READABLE if events == 0
    return true if events & READABLE != 0 && __buffered > 0

    (got = __await(events, timeout)) ? self : got
  end

  # ---------- the rest ----------

  def fcntl(command, arg = 0) = __control(command, arg, false)
  def ioctl(command, arg = 0) = __control(command, arg, true)

  ADVICE__ = { normal: 0, sequential: 2, random: 1, willneed: 3, dontneed: 4, noreuse: 5 }.freeze

  def advise(advice, offset = 0, length = 0)
    raise TypeError, "wrong argument type #{Errno.__type(advice)} (expected Symbol)" unless Symbol === advice

    number = ADVICE__[advice] or raise NotImplementedError, "Unsupported advice: #{advice.inspect}"
    offset ||= 0
    length ||= 0
    error = __advise(number, offset, length)
    Errno.__fail(error, "#{inspect} (#{offset}, #{length}, #{advice.inspect})") if error != 0
    nil
  end
end

module Kernel
  private

  def print(*items) = __print_to($stdout, items)

  def __print_to(out, items)
    items = [$_] if items.empty?
    between = $,
    after = $\
    __deprecated("$, is set to non-nil value") if items.size > 1 && !between.nil?
    if between.nil?
      items.each { |item| out.write(item) }
    else
      items.each_with_index do |item, i|
        out.write(between) unless i == 0
        out.write(item)
      end
    end
    out.write(after) unless after.nil?
    nil
  end

  def putc(item) = $stdout.putc(item)

  def printf(*args)
    return nil if args.empty?

    out = String === args[0] ? $stdout : args.shift
    out.write(format(*args))
    nil
  end

  def select(...) = IO.select(...)

  def syscall(*args)
    if $VERBOSE && Warning[:deprecated]
      __caution("We plan to remove a syscall function at future release. DL(Fiddle) provides safer alternative.")
    end
    raise ArgumentError, "too few arguments for syscall" if args.empty?
    raise ArgumentError, "too many arguments for syscall" if args.size > 8

    number = Integer.__int(args.shift)
    # Texts are converted from the last one on.
    args = args.reverse.map { |arg| (text = String.try_convert(arg)) ? text : Integer.__int(arg) }.reverse
    args.each { |arg| raise FrozenError.__new("can't modify frozen String: #{arg.inspect}", receiver: arg) if String === arg && arg.frozen? }
    IO.__syscall(number, args)
  end

  def open(name, *args, **opts, &block)
    if name.respond_to?(:to_open, true)
      io = name.__send__(:to_open, *args, **opts)
      return io unless block

      return IO.__closing(io) { yield io }
    end
    path = File.__path(name)
    if path.start_with?("|")
      __deprecated("Calling Kernel#open with a leading '|' is deprecated and will be removed in Ruby 4.0; use IO.popen instead")
      return IO.popen(path.byteslice(1..), *args, **opts, &block)
    end
    File.open(path, *args, **opts, &block)
  end
end

# What these libraries add comes with them.
RubyVM::FrozenCore.built_in["io/wait"] = lambda do
  class IO
    def ready?
      __may(1)
      __buffered > 0 || (__await(READABLE, 0) ? self : nil)
    end

    def nread
      __may(1)
      (count = __buffered) > 0 ? count : __unread
    end
  end
end
RubyVM::FrozenCore.built_in["io/nonblock"] = lambda do
  class IO
    def nonblock? = __nonblock(nil)

    def nonblock=(value)
      __nonblock(value ? true : false)
    end

    def nonblock(value = true)
      old = __nonblock(nil)
      __nonblock(value ? true : false)
      yield self
    ensure
      __nonblock(old) unless old.nil? || closed?
    end
  end
end
RubyVM::FrozenCore.built_in["fcntl"] = lambda do
  module Fcntl
    VERSION = "1.1.0"
    IO.__constants(4).each { |name, value| const_set(name, value) }
  end
end
