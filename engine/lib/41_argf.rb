# ARGF and what Kernel reads from it, after CRuby's io.c.
ARGV = Process.__arguments
ARGF = Class.__new do
  include Enumerable

  def self.name = "ARGF.class"
  def self.to_s = "ARGF.class"
  def self.inspect = "ARGF.class"

  # @__next: 1 to go on to the next file, 0 while in one, -1 when it is `$stdin`.
  # @__state: 0 before anything was read, 1 after, -1 when the file was just closed.
  def initialize(*argv)
    @__argv = argv
    @__next = 0
    @__state = 0
    @__lineno = 0
    @__inplace = false
    @__file = @__filename = nil
  end

  def initialize_copy(other)
    @__argv = @__argv.dup
    if @__global
      @__lineno = other.lineno
      @__global = false
    end
    self
  end
  private :initialize_copy

  def __global(argv)
    @__argv = argv
    @__global = true
    self
  end

  def to_s = "ARGF"
  alias inspect to_s
  def argv = @__argv

  # ---------- going from file to file ----------

  def __next_file
    binary = IO === $stdout && $stdout.binmode?
    if @__state == 0
      @__next = @__argv.empty? ? -1 : 1
      @__state = 1
    elsif @__next == -1 && !@__argv.empty? then @__next = 1
    end

    if @__next == 1
      __close_file if @__state == 1
      return false unless __open_next(binary)

      @__next = 0
    elsif @__next == -1
      __at($stdin, "-")
      if @__inplace != false
        __rb_warn("Can't do inplace edit for stdio")
        $stdout = STDOUT
      end
    end
    @__state = 1 if @__state == -1
    true
  end

  def __at(file, name)
    @__file = file
    @__filename = name
    IO.__argf_file = IO === file ? file : nil if @__global
  end

  def __open_next(binary)
    while true
      if @__argv.empty?
        @__next = 1
        return false
      end
      name = File.__path(@__argv.shift)
      if name == "-"
        __at($stdin, name)
        break if @__inplace == false

        __rb_warn("Can't do inplace edit for stdio; skipping")
        next
      end
      @__filename = name
      file = File.open(name)
      if @__inplace != false
        out = __replace(file, name)
        unless out
          file.__close
          next
        end
        $stdout = out
        out.binmode if binary
        file.instance_variable_set(:@__tied, out)
      end
      __at(file, name)
      break
    end
    if IO === @__file
      @__file.binmode if @__binmode
      @__file.set_encoding(*@__encodings) if @__encodings
    end
    true
  end

  # Puts a new file in the place of one that is read, which is kept under another name if there is a suffix.
  def __replace(file, name)
    $stdout.close if IO === $stdout && !$stdout.equal?(STDOUT)
    old = file.stat
    if @__inplace.nil?
      begin
        File.unlink(name)
      rescue SystemCallError => e
        __rb_warn("Can't remove #{name}: #{Errno.__text(e.errno)}, skipping file")
        return nil
      end
    else
      kept = begin
        name + @__inplace.encode(name.encoding)
      rescue EncodingError
        name + @__inplace
      end
      begin
        File.rename(name, kept)
      rescue SystemCallError => e
        __rb_warn("Can't rename #{name} to #{kept}: #{Errno.__text(e.errno)}, skipping file")
        return nil
      end
    end
    out = File.open(name, File::WRONLY | File::CREAT | File::TRUNC, 0o666)
    made = out.stat
    out.chmod(old.mode)
    if old.uid != made.uid || old.gid != made.gid
      begin
        out.chown(old.uid, old.gid)
      rescue SystemCallError => e
        if Process.uid == 0 && made.uid == 0
          __rb_warn("Can't set owner/group of #{name} to same as #{kept || name}: #{Errno.__text(e.errno)}, skipping file")
          out.close
          File.unlink(name)
          return nil
        end
      end
    end
    out
  end

  def __close_file
    return if @__file.equal?($stdin)

    @__file.instance_variable_set(:@__tied, nil) if IO === @__file
    @__file.close if @__file.respond_to?(:close)
    @__state = -1
  end

  def __go_on
    __close_file
    @__next = 1
  end

  # Whether `$stdin` is something else than a stream: then its own methods are asked.
  def __other? = @__file.equal?($stdin) && !(IO === @__file)
  def __end_of_file = raise(EOFError, "end of file reached")

  # ---------- reading ----------

  # What `yield` reads from the file, or from the first of the next ones that still has something.
  def __read_one
    while __next_file
      got = yield @__file
      return got unless got.nil? && @__next != -1

      __go_on
    end
    nil
  end

  def gets(*args, **opts)
    self.__last_line = __line(args, opts)
  end

  def __line(args, opts)
    count = lineno
    while __next_file
      line = opts.empty? ? @__file.gets(*args) : @__file.gets(*args, **opts)
      break unless line.nil? && @__next != -1 && !__other?

      __go_on
    end
    self.lineno = count + 1 unless line.nil?
    line
  end

  def readline(*args, **opts)
    __end_of_file unless __next_file
    return @__file.readline(*args, **opts) if __other?

    line = __line(args, opts)
    self.__last_line = line
    line.nil? ? __end_of_file : line
  end

  def readlines(*args, **opts)
    count = lineno
    lines = []
    while __next_file
      other = __other?
      lines.concat(@__file.readlines(*args, **opts))
      __close_file unless other
      @__next = 1
      self.lineno = count + lines.size
    end
    @__state = 0
    lines
  end
  alias to_a readlines

  def read(length = nil, buffer = nil)
    want = length.nil? ? nil : Integer.__int(length)
    unless buffer.nil?
      buffer = String.__given(buffer)
      buffer.clear
    end
    text = buffer
    while __next_file
      part = @__file.read(want)
      if text.nil? then text = part
      elsif part then text << part
      end
      if part.nil? || length.nil?
        break if @__next == -1

        __go_on
      else
        want = Integer.__int(length) - text.bytesize
        break if want <= 0
      end
    end
    text
  end

  def readpartial(length, buffer = nil) = __part(length, buffer, nil) { |file| file.readpartial(*[length, buffer].compact) }

  def read_nonblock(length, buffer = nil, exception: true)
    __part(length, buffer, exception) { |file| file.read_nonblock(*[length, buffer].compact, exception: exception) }
  end

  def __part(_length, buffer, exception)
    buffer = String.__given(buffer) unless buffer.nil?
    unless __next_file
      buffer&.clear
      __end_of_file
    end
    begin
      part = yield @__file
    rescue EOFError
      nil
    end
    return part unless part.nil?

    last = @__next == -1
    unless last
      __go_on
      last = @__argv.empty?
    end
    return buffer || +"" unless last

    exception == false ? nil : __end_of_file
  end

  def getc = __read_one(&:getc)
  def getbyte = __read_one(&:getbyte)

  def readchar
    while true
      __end_of_file unless __next_file
      char = @__file.getc
      return char unless char.nil? && @__next != -1

      __go_on
    end
  end

  def readbyte
    return nil unless __next_file
    return @__file.readbyte if __other?

    getbyte || __end_of_file
  end

  # ---------- each ----------

  # Runs a file's own `each_...`, and stops it when the block closed the file or went on to another.
  def __each_of(name, args = [], opts = {})
    file = @__file
    stopped = false
    file.__send__(name, *args, **opts) do |item|
      self.lineno += 1 if name == :each_line && !@__global
      yield item
      if @__state == -1 || !file.equal?(@__file)
        stopped = true
        break
      end
    end
    @__next = 1 unless stopped
  end

  def each_line(*args, **opts, &block)
    return __to_enum(__called, *args, **opts) unless block

    __each_of(:each_line, args, opts, &block) while __next_file
    self
  end
  alias each each_line

  def each_byte(&block)
    return __to_enum(:each_byte) unless block

    __each_of(:each_byte, &block) while __next_file
    self
  end

  def each_char(&block)
    return __to_enum(:each_char) unless block

    __each_of(:each_char, &block) while __next_file
    self
  end

  def each_codepoint(&block)
    return __to_enum(:each_codepoint) unless block

    __each_of(:each_codepoint, &block) while __next_file
    self
  end

  # ---------- about the file being read ----------

  def fileno
    raise ArgumentError, "no stream" unless __next_file

    @__file.fileno
  end
  alias to_i fileno

  def to_io
    __next_file
    __other? ? @__file.to_io : @__file
  end

  def file
    __next_file
    @__file
  end

  def filename
    __next_file
    @__filename
  end
  alias path filename

  def tell
    raise ArgumentError, "no stream to tell" unless __next_file

    @__file.tell
  end
  alias pos tell

  def seek(...)
    raise ArgumentError, "no stream to seek" unless __next_file

    @__file.seek(...)
  end

  def pos=(offset)
    raise ArgumentError, "no stream to set position" unless __next_file

    @__file.pos = offset
  end

  def rewind
    raise ArgumentError, "no stream to rewind" unless __next_file
    return @__file.rewind if __other?

    count = @__file.lineno
    @__file.rewind
    self.lineno -= count unless @__global
    0
  end

  def eof
    __next_file
    return false unless @__file
    return true if @__state == 0

    __next_file
    raise IOError, "ARGF is not opened for reading" if !__other? && @__file.closed?

    @__file.eof? ? true : false
  end
  alias eof? eof

  def binmode
    @__binmode = true
    __next_file
    @__file.binmode
    self
  end

  def binmode? = @__binmode ? true : false

  def external_encoding = @__file ? @__file.external_encoding : Encoding.default_external
  def internal_encoding = @__file ? @__file.internal_encoding : Encoding.default_external

  def set_encoding(*args, **opts)
    raise ArgumentError, "no stream to set encoding" unless __next_file

    @__file.set_encoding(*args, **opts)
    @__encodings = args
    self
  end

  def skip
    __go_on if @__state != 0 && @__next == 0
    self
  end

  def close
    __next_file
    __close_file
    @__next = 1 if @__next != -1
    @__global ? IO.__argf_count = 0 : @__lineno = 0
    self
  end

  def closed?
    __next_file
    @__file.closed?
  end

  def lineno = @__global ? IO.__argf_line : @__lineno

  def lineno=(count)
    count = Integer.__int32(count)
    @__global ? IO.__argf_line = count : @__lineno = count
  end

  # ---------- writing in place ----------

  def inplace_mode = @__inplace == false ? nil : @__inplace.nil? ? +"" : @__inplace.dup

  def inplace_mode=(suffix)
    if !suffix then @__inplace = false
    else
      suffix = String.__given(suffix)
      raise ArgumentError, "string contains null byte" if suffix.encoding.ascii_compatible? && suffix.include?("\0")

      @__inplace = suffix.empty? ? nil : suffix
    end
  end

  def to_write_io
    raise IOError, "not opened for writing" unless @__file

    IO === @__file ? @__file.__out : @__file
  end

  def write(text) = to_write_io.write(text)
  def print(*items) = __print_to(self, items)

  def puts(*items)
    IO.__puts_to(self, items)
    nil
  end

  def printf(format = (none = true; nil), *args)
    write(Kernel.format(format, *args)) unless none
    nil
  end

  def putc(item)
    write(String === item ? item[0] : (Integer.__int(item) & 255).chr)
    item
  end
end.new.__global(ARGV)

module Kernel
  private

  def gets(...) = ARGF.gets(...)
  def readline(...) = ARGF.readline(...)
  def readlines(...) = ARGF.readlines(...)
end
