# IO::Buffer, after CRuby's io_buffer.c. The memory itself is in src/buffer.blood and c/os_buffer.c.
class IO::Buffer
  include Comparable

  class LockedError < RuntimeError; end
  class AllocationError < RuntimeError; end
  class AccessError < RuntimeError; end
  class InvalidatedError < RuntimeError; end
  class MaskError < ArgumentError; end

  PAGE_SIZE = __page
  DEFAULT_SIZE = (size = ENV["RUBY_IO_BUFFER_DEFAULT_SIZE"].to_i) > 0 ? size : [65_536, PAGE_SIZE].max
  EXTERNAL = 1
  INTERNAL = 2
  MAPPED = 4
  SHARED = 8
  LOCKED = 32
  PRIVATE = 64
  READONLY = 128
  LITTLE_ENDIAN = 4
  BIG_ENDIAN = 8
  HOST_ENDIAN = [1].pack("S") == "\1\0" ? LITTLE_ENDIAN : BIG_ENDIAN
  NETWORK_ENDIAN = BIG_ENDIAN

  FILE__ = 256
  GIVEN__ = EXTERNAL | INTERNAL | MAPPED | SHARED | LOCKED | PRIVATE | READONLY
  # How each type is packed, and its size.
  TYPES__ = {
    U8: ["C", 1], S8: ["c", 1], u16: ["S<", 2], U16: ["S>", 2], s16: ["s<", 2], S16: ["s>", 2], u32: ["L<", 4], U32: ["L>", 4],
    s32: ["l<", 4], S32: ["l>", 4], u64: ["Q<", 8], U64: ["Q>", 8], s64: ["q<", 8], S64: ["q>", 8], f32: ["e", 4], F32: ["g", 4],
    f64: ["E", 8], F64: ["G", 8]
  }.freeze

  class << self
    def for(string)
      string = Errno.__str(string)
      return __over(string.frozen? && !block_given? ? string : string.dup.freeze, READONLY) unless block_given?

      begin
        buffer = __over(string, 0)
        locked = __lock(string, true)
        yield buffer
      ensure
        buffer&.free
        __lock(string, false) if locked
      end
    end

    def string(length)
      length = Integer.__int(length)
      raise ArgumentError, "negative string size (or size too big)" if length < 0

      raise LocalJumpError, "no block given" unless block_given?

      string = "\0".b * length
      self.for(string) { |buffer| yield buffer }
      string
    end

    def __over(string, flags)
      flags |= EXTERNAL
      flags |= READONLY if string.frozen?
      __alloc.__from(string, __address(string, flags & READONLY == 0), string.bytesize, flags)
    end

    def map(io, size = nil, offset = 0, flags = 0)
      if size.nil?
        if IO === io
          # What was written and not sent yet counts.
          io.flush
          size = io.stat.size
        else size = Integer.__int(io.size)
        end
      else size = __count(size, "Size")
      end
      offset = Integer.__int(offset)
      flags = __flags(flags)
      __experimental
      raise TypeError, "expected IO or #fileno, #{io.class} given" unless IO === io || io.respond_to?(:fileno)

      at = __map_memory(io.fileno, size, offset, flags)
      Errno.__fail(-at, "io_buffer_map_file:mmap") if at < 0
      kind = flags & (READONLY | PRIVATE) | MAPPED | FILE__
      kind |= EXTERNAL | SHARED if flags & PRIVATE == 0
      __alloc.__set_piece(at, size, kind)
    end

    def size_of(type)
      return __type(type)[1] unless Array === type

      type.sum { |one| __type(one)[1] }
    end

    def __type(name)
      raise TypeError, "wrong argument type #{Errno.__type(name)} (expected Symbol)" unless Symbol === name

      TYPES__[name] || raise(ArgumentError, "Invalid type name!")
    end

    # A number that must not be negative.
    def __count(number, what)
      raise TypeError, "not an Integer" unless Integer === number
      raise ArgumentError, "#{what} can't be negative!" if number < 0
      raise RangeError, "bignum too big to convert into `unsigned long'" if number >= 1 << 64

      number
    end

    def __flags(number)
      number = __count(number, "Flags")
      Process.__unsigned(number) & GIVEN__
    end

    def __kind_for(size) = size >= PAGE_SIZE ? MAPPED : INTERNAL

    def __experimental
      return if @__warned

      @__warned = true
      return unless Warning[:experimental]

      __rb_warn("IO::Buffer is experimental and both the Ruby and C interface may change in the future!")
    end

    def __want(buffer)
      IO::Buffer === buffer ? buffer : raise(TypeError, "wrong argument type #{Errno.__type(buffer)} (expected IO::Buffer)")
    end

    # A scheduler's hook on memory that is lent to it: what it read, how much it wrote, or below 0 the error.
    def __scheduled(scheduler, hook, io, data, size, from)
      buffer = __alloc
      if data then buffer.__from(nil, IO::Buffer.__new_memory([data.bytesize, 1].max, INTERNAL), data.bytesize, INTERNAL)
      else buffer.__from(nil, IO::Buffer.__new_memory(size, INTERNAL), size, INTERNAL)
      end
      IO::Buffer.__put(buffer.__piece[0], data) if data
      at, room, flags = buffer.__piece
      buffer.__set_piece(at, room, flags | LOCKED | (data ? READONLY : 0))
      begin
        result = scheduler.__send__(hook, io, buffer, *from, 0, 0)
        result = Integer.__int(result)
        data || result < 0 ? result : IO::Buffer.__get(at, [result, room].min)
      ensure
        buffer.__lock_as(false)
        buffer.free
      end
    end

    # A value as the bytes of its type, cut as C cuts it.
    def __packed(format, size, value)
      case format
      when "e", "g", "E", "G" then value = Numeric.__double(value)
      when /q/i
        value = Integer.__int(value)
        if format.start_with?("Q") ? !value.between?(-(1 << 63), (1 << 64) - 1) : !value.between?(-(1 << 63), (1 << 63) - 1)
          raise RangeError, "bignum too big to convert into `#{"unsigned " if format.start_with?("Q")}long long'"
        end
      when /[CSL]/ then value = Process.__unsigned(value)
      else value = Integer.__int32(value)
      end
      value &= (1 << size * 8) - 1 if Integer === value
      [value].pack(format)
    end
  end

  # ---------- the memory ----------

  def __from(source, at, size, flags)
    @__source = source
    __set_piece(at, size, flags)
  end

  def __allocate(size, flags)
    return if size == 0

    # More than any address can hold.
    Errno.__fail(Errno::ENOMEM::Errno, "io_buffer_map_memory:mmap") if size >= 1 << 47
    at = IO::Buffer.__new_memory(size, flags)
    Errno.__fail(-at, "io_buffer_map_memory:mmap") if at < 0
    raise AllocationError, "Could not allocate buffer!" if at == 0

    __set_piece(at, size, flags)
  end

  def initialize(size = DEFAULT_SIZE, flags = (none = true; nil))
    IO::Buffer.__experimental
    size = IO::Buffer.__count(size, "Size")
    __allocate(size, none ? IO::Buffer.__kind_for(size) : IO::Buffer.__flags(flags))
  end

  def initialize_copy(source)
    @__source = nil
    at, size = IO::Buffer.__want(source).__readable
    __allocate(size, IO::Buffer.__kind_for(size))
    IO::Buffer.__move(__piece[0], at, size) if size > 0
  end

  # Whether what it is a part of still has these bytes.
  def valid?
    return true if @__source.nil?

    at, size = __piece
    if String === @__source then whole, length = IO::Buffer.__address(@__source, false), @__source.bytesize
    else whole, length = @__source.valid? ? @__source.__piece : [0, 0]
    end
    whole != 0 && at >= whole && at + size <= whole + length
  end

  def __readable
    raise InvalidatedError, "Buffer has been invalidated!" unless valid?

    __piece
  end

  def __writable
    raise AccessError, "Buffer is not writable!" if __piece[2] & READONLY != 0 || (@__source && @__source.frozen? && !IO::Buffer.__held?(@__source))
    raise InvalidatedError, "Buffer is invalid!" unless valid?

    IO::Buffer.__touched(__string)
    __piece
  end

  # The string that has the bytes, if one has.
  def __string = String === @__source ? @__source : @__source&.__string

  def size = __piece[1]
  def null? = __piece[0] == 0
  def empty? = size == 0
  def external? = __piece[2] & EXTERNAL != 0
  def internal? = __piece[2] & INTERNAL != 0
  def mapped? = __piece[2] & MAPPED != 0
  def shared? = __piece[2] & SHARED != 0
  def locked? = __piece[2] & LOCKED != 0
  def private? = __piece[2] & PRIVATE != 0
  def readonly? = __piece[2] & READONLY != 0

  def __lock_as(on)
    at, size, flags = __piece
    __set_piece(at, size, on ? flags | LOCKED : flags & ~LOCKED)
  end

  def locked
    raise LockedError, "Buffer already locked!" if locked?

    __lock_as(true)
    result = yield self
    __lock_as(false)
    result
  end

  def free
    raise LockedError, "Buffer is locked!" if locked?

    at, size, flags = __piece
    if at != 0
      IO::Buffer.__free_memory(at, size, flags)
      @__source = nil
      __set_piece(0, 0, 0)
    end
    self
  end

  def transfer
    raise LockedError, "Cannot transfer ownership of locked buffer!" if locked?

    made = self.class.__alloc.__from(@__source, *__piece)
    @__source = nil
    __set_piece(0, 0, __piece[2])
    made
  end

  def resize(new_size)
    new_size = IO::Buffer.__count(new_size, "Size")
    raise LockedError, "Cannot resize locked buffer!" if locked?

    at, size, flags = __piece
    if at == 0
      __allocate(new_size, IO::Buffer.__kind_for(new_size))
      return self
    end
    raise AccessError, "Cannot resize external buffer!" if flags & EXTERNAL != 0

    if flags & (INTERNAL | MAPPED) == 0
      kept = IO::Buffer.__get(at, [size, new_size].min)
      @__source = nil
      __set_piece(0, 0, 0)
      __allocate(new_size, IO::Buffer.__kind_for(new_size))
      IO::Buffer.__put(__piece[0], kept) if new_size > 0
    elsif flags & INTERNAL != 0 && new_size == 0 then free
    else
      got = new_size < 1 << 47 ? IO::Buffer.__resize_memory(at, size, new_size, flags) : -Errno::ENOMEM::Errno
      Errno.__fail(-got, "rb_io_buffer_resize:#{flags & INTERNAL != 0 ? "realloc" : "mremap"}") if got < 0
      __set_piece(got, new_size, flags)
    end
    self
  end

  # ---------- showing ----------

  def to_s
    at, size, flags = __piece
    text = +"#<#{self.class} 0x#{at.to_s(16).rjust(16, "0")}+#{size}"
    text << " NULL" if at == 0
    { EXTERNAL => "EXTERNAL", INTERNAL => "INTERNAL", MAPPED => "MAPPED", FILE__ => "FILE", SHARED => "SHARED", LOCKED => "LOCKED",
      PRIVATE => "PRIVATE", READONLY => "READONLY" }.each { |flag, name| text << " #{name}" if flags & flag != 0 }
    text << " SLICE" unless @__source.nil?
    text << " INVALID" unless valid?
    text << ">"
  end

  def inspect
    text = to_s
    return text unless valid?

    at, size = __piece
    shown = [size, 256].min
    text << "\n" << IO::Buffer.__dump(IO::Buffer.__get(at, shown), 16, 0) if shown > 0
    text << "\n(and #{size - shown} more bytes not printed)" if size > shown
    text
  end

  def self.__dump(bytes, width, offset)
    lines = []
    0.step(bytes.bytesize - 1, width) do |i|
      line = bytes.byteslice(i, width)
      hex = line.unpack("C*").map { |byte| " %02x" % byte }.join
      lines << "0x%08x #{hex.ljust(width * 3)} #{line.gsub(/[^ -~]/n, ".")}" % (offset + i)
    end
    lines.join("\n")
  end

  def hexdump(offset = nil, length = nil, width = 16)
    offset, length = __part(offset, length)
    width = IO::Buffer.__count(width, "Width")
    raise ArgumentError, "Width must be at least 1!" if width < 1

    __check(offset, length)
    return nil if !valid? || null?

    IO::Buffer.__dump(IO::Buffer.__get(__piece[0] + offset, length), width, offset)
  end

  # ---------- parts ----------

  # Offset and length, with the rest of the buffer when no length is given.
  def __part(offset, length)
    offset = offset.nil? ? 0 : IO::Buffer.__count(offset, "Offset")
    return [offset, IO::Buffer.__count(length, "Length")] unless length.nil?
    raise ArgumentError, "The given offset is bigger than the buffer size!" if offset > size

    [offset, size - offset]
  end

  def __check(offset, length)
    raise ArgumentError, "Specified offset+length is bigger than the buffer size!" if offset + length > size
  end

  def slice(offset = nil, length = nil)
    offset, length = __part(offset, length)
    __check(offset, length)
    at, _, flags = __piece
    self.class.__alloc.__from(@__source || self, at + offset, length, flags & READONLY)
  end

  def <=>(other)
    at, size = __readable
    its, its_size = IO::Buffer.__want(other).__readable
    size == its_size ? IO::Buffer.__order(at, its, size) : size <=> its_size
  end

  def clear(value = 0, offset = nil, length = nil)
    value = Process.__unsigned(value) & 255
    offset, length = __part(offset, length)
    at, = __writable
    __check(offset, length)
    IO::Buffer.__fill(at + offset, value, length)
    self
  end

  # ---------- values ----------

  def __room(offset, size)
    raise ArgumentError, "Type extends beyond end of buffer! (offset=#{offset} > size=#{size})" if offset > size
  end

  def __value(at, room, type, offset)
    format, size = IO::Buffer.__type(type)
    __room(offset + size, room)
    IO::Buffer.__get(at + offset, size).unpack1(format)
  end

  def get_value(type, offset)
    offset = IO::Buffer.__count(offset, "Offset")
    at, room = __readable
    __value(at, room, type, offset)
  end

  def get_values(types, offset)
    offset = IO::Buffer.__count(offset, "Offset")
    at, room = __readable
    raise ArgumentError, "Argument buffer_types should be an array!" unless Array === types

    types.map do |type|
      value = __value(at, room, type, offset)
      offset += IO::Buffer.size_of(type)
      value
    end
  end

  def __put_value(at, room, type, offset, value)
    format, size = IO::Buffer.__type(type)
    __room(offset + size, room)
    IO::Buffer.__put(at + offset, IO::Buffer.__packed(format, size, value))
    offset + size
  end

  def set_value(type, offset, value)
    offset = IO::Buffer.__count(offset, "Offset")
    at, room = __writable
    __put_value(at, room, type, offset, value)
  end

  def set_values(types, offset, values)
    raise ArgumentError, "Argument buffer_types should be an array!" unless Array === types
    raise ArgumentError, "Argument values should be an array!" unless Array === values
    raise ArgumentError, "Argument buffer_types and values should have the same length!" if types.size != values.size

    offset = IO::Buffer.__count(offset, "Offset")
    at, room = __writable
    types.each_with_index { |type, i| offset = __put_value(at, room, type, offset, values[i]) }
    offset
  end

  # The values from an offset on, and where the first is.
  def __run(type, offset, count)
    at, room = __readable
    raise TypeError, "wrong argument type #{Errno.__type(type)} (expected Symbol)" unless Symbol === type

    offset = offset ? IO::Buffer.__count(offset, "Offset") : 0
    if count then count = IO::Buffer.__count(count, "Count")
    else
      raise ArgumentError, "The given offset is bigger than the buffer size!" if offset > room

      count = (room - offset) / IO::Buffer.__type(type)[1]
    end
    return [[], offset, 1, false] if count == 0

    format, size = IO::Buffer.__type(type)
    fits = [count, room > offset ? (room - offset) / size : 0].min
    [IO::Buffer.__get(at + offset, fits * size).unpack("#{format}*"), offset, size, fits < count]
  end

  def each(type = (none = true; :U8), offset = (first = true; nil), count = (all = true; nil))
    return __to_enum(:each, *[type, offset, count].first(none ? 0 : first ? 1 : all ? 2 : 3)) unless block_given?

    values, offset, size, more = __run(type, offset, count)
    values.each do |value|
      yield offset, value
      offset += size
    end
    __room(offset + size, self.size) if more
    self
  end

  def values(type = :U8, offset = nil, count = nil)
    values, offset, size, more = __run(type, offset, count)
    __room(offset + (values.size + 1) * size, self.size) if more
    values
  end

  def each_byte(offset = (none = true; nil), count = (all = true; nil), &block)
    return __to_enum(:each_byte, *[offset, count].first(none ? 0 : all ? 1 : 2)) unless block

    # As in CRuby, the first argument is passed over.
    __run(:U8, count, nil)[0].each(&block)
    self
  end

  # ---------- copying ----------

  def __copy_in(at, size, offset, length, from)
    offset = offset.nil? ? raise(TypeError, "not an Integer") : IO::Buffer.__count(offset, "Offset")
    from = from.nil? ? raise(TypeError, "not an Integer") : IO::Buffer.__count(from, "Offset")
    raise ArgumentError, "The given source offset is bigger than the source itself!" if from > size

    length = length.nil? ? size - from : IO::Buffer.__count(length, "Length")
    to, = __writable
    __check(offset, length)
    raise ArgumentError, "The computed source range exceeds the size of the source buffer!" if from + length > size

    IO::Buffer.__move(to + offset, at + from, length)
    length
  end

  def copy(source, offset = 0, length = nil, source_offset = 0)
    at, size = IO::Buffer.__want(source).__readable
    __copy_in(at, size, offset, length, source_offset)
  end

  def set_string(source, offset = 0, length = nil, source_offset = 0)
    source = Errno.__str(source)
    __copy_in(IO::Buffer.__address(source, false), source.bytesize, offset, length, source_offset)
  end

  def get_string(offset = nil, length = nil, encoding = (none = true; nil))
    offset, length = __part(offset, length)
    at, = __readable
    encoding = none ? Encoding::BINARY : Encoding.find(encoding)
    __check(offset, length)
    IO::Buffer.__get(at + offset, length).force_encoding(encoding)
  end

  # ---------- bits ----------

  def __masked(operation, mask)
    at, size = IO::Buffer.__want(mask).__piece
    raise MaskError, "Zero-length mask given!" if size == 0

    made = IO::Buffer.__new(self.size)
    IO::Buffer.__mask(operation, made.__piece[0], __piece[0], self.size, at, size)
    made
  end

  def &(mask) = __masked(0, mask)
  def |(mask) = __masked(1, mask)
  def ^(mask) = __masked(2, mask)

  def ~
    made = IO::Buffer.__new(size)
    IO::Buffer.__mask(3, made.__piece[0], __piece[0], size, made.__piece[0], 1)
    made
  end

  def __mask_here(operation, mask)
    at, size = IO::Buffer.__want(mask).__piece
    raise MaskError, "Zero-length mask given!" if size == 0

    (low, room), (high,) = [__piece, [at, size]].sort_by(&:first)
    raise MaskError, "Mask overlaps source buffer!" if high <= low + room

    mine, length = __writable
    IO::Buffer.__mask(operation, mine, mine, length, at, size)
    self
  end

  def and!(mask) = __mask_here(0, mask)
  def or!(mask) = __mask_here(1, mask)
  def xor!(mask) = __mask_here(2, mask)

  def not!
    at, size = __writable
    IO::Buffer.__mask(3, at, at, size, at, 1)
    self
  end

  # ---------- input and output ----------

  def __span(length, offset)
    offset, length = __part(offset, length)
    [length, offset]
  end

  def __transfer(operation, hook, io, from, length, offset)
    if (scheduler = Fiber.current_scheduler) && scheduler.respond_to?(hook, true)
      return scheduler.__send__(hook, io, self, *from, length, offset)
    end

    __check(offset, length)
    number = io.fileno
    at, size = operation.even? ? __writable : __readable
    mine = !locked?
    __lock_as(true) if mine
    begin
      IO::Buffer.__transfer(operation, number, at + offset, size - offset, length, from || 0)
    ensure
      __lock_as(false) if mine
    end
  end

  def read(io, length = nil, offset = nil) = __transfer(0, :io_read, io, nil, *__span(length, offset))
  def write(io, length = nil, offset = nil) = __transfer(1, :io_write, io, nil, *__span(length, offset))
  def pread(io, from, length = nil, offset = nil) = __transfer(2, :io_pread, io, Integer.__int(from), *__span(length, offset))
  def pwrite(io, from, length = nil, offset = nil) = __transfer(3, :io_pwrite, io, Integer.__int(from), *__span(length, offset))
end
