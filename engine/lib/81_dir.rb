# Directories: src/fs.blood reads them, src/glob.blood matches names.
class Dir
  include Enumerable

  class << self
    def open(name, encoding: nil)
      dir = __new(name, encoding: encoding)
      return dir unless block_given?

      begin
        yield dir
      ensure
        dir.close
      end
    end

    def for_fd(fd)
      dir = __alloc
      dir.__open_fd(fd)
      dir
    end

    def [](*patterns, base: nil, sort: true) = __find(patterns.size == 1 ? patterns[0] : patterns, 0, base, sort)

    def glob(pattern, _flags = 0, flags: _flags, base: nil, sort: true, &block)
      found = __find(Array.try_convert(pattern) || pattern, flags, base, sort)
      return found unless block

      found.each(&block)
      nil
    end

    def foreach(name, encoding: nil, &block)
      return encoding ? __to_enum(:foreach, name, encoding: encoding) : __to_enum(:foreach, name) unless block

      open(name, encoding: encoding) { |dir| dir.each(&block) }
      nil
    end

    def each_child(name, encoding: nil, &block)
      return encoding ? __to_enum(:each_child, name, encoding: encoding) : __to_enum(:each_child, name) unless block

      open(name, encoding: encoding) { |dir| dir.each_child(&block) }
      nil
    end

    def entries(name, encoding: nil) = open(name, encoding: encoding) { |dir| dir.__names(false) }
    def children(name, encoding: nil) = open(name, encoding: encoding) { |dir| dir.__names(true) }

    def mkdir(path, mode = 0o777) = __do(2, path, Errno.__int(mode))
    def rmdir(path) = __do(1, path, 0)
    alias delete rmdir
    alias unlink rmdir
    def chroot(path) = __do(7, path, 0)

    def chdir(path = (none = true), &block)
      if none
        path = ENV["HOME"] || ENV["LOGDIR"] or raise ArgumentError, "HOME/LOGDIR not set"
      else
        path = File.path(path)
      end
      __check_move(block)
      return __go(path, "chdir_path") unless block

      back = pwd
      __moved(-> { __go(path, "dir_chdir0") }, -> { __go(back, "dir_chdir0") }) { yield path }
    end

    def fchdir(fd, &block)
      fd = Errno.__int(fd)
      __check_move(block)
      return __go(fd, nil) unless block

      back = __new(".")
      begin
        __moved(-> { __go(fd, nil) }, -> { __go(back.fileno, nil) }) { yield }
      ensure
        back.close
      end
    end

    private

    def __check_move(block)
      return unless @__depth

      raise RuntimeError, "conflicting chdir during another chdir block" unless @__mover.equal?(Thread.current)

      __rb_warn("conflicting chdir during another chdir block") unless block
    end

    def __moved(go, back)
      go.call
      @__depth = (@__depth || 0) + 1
      @__mover ||= Thread.current
      begin
        yield
      ensure
        @__depth -= 1
        @__depth = @__mover = nil if @__depth == 0
        back.call
      end
    end

    def __find(patterns, flags, base, sort)
      raise ArgumentError, "expected true or false as sort: #{sort.inspect}" unless sort == true || sort == false

      unless base.nil? || Dir === base
        base = File.path(base)
        base = nil if base.empty?
      end
      if String === patterns
        raise ArgumentError, "nul-separated glob pattern is deprecated" if patterns.b.include?("\0")

        patterns.encoding.ascii_compatible? or
          raise Encoding::CompatibilityError, "incompatible character encodings: #{patterns.encoding} and US-ASCII"
        patterns = [patterns]
      else
        patterns = Array === patterns ? patterns.map { |pattern| File.path(pattern) } : [File.path(patterns)]
      end
      __glob(patterns, Errno.__int(flags) | (sort ? 0 : 64), base)
    end
  end

  def initialize(name, encoding: nil)
    @__enc = encoding.nil? ? nil : __encoding_index(encoding)
    @__path = nil
    @__path = __open(name).freeze
  end

  def __index = @__enc ||= __encoding_index(Encoding.find("filesystem"))

  def __names(children)
    names = []
    __walk(children) { |name| names << name }
    names
  end

  def __walk(children)
    rewind
    index = __index
    while (name = __read(index))
      next if children && (name == "." || name == "..")

      yield name
    end
    self
  end

  def each(&block)
    return __to_enum(:each) unless block

    __walk(false, &block)
  end

  def each_child(&block)
    return __to_enum(:each_child) unless block

    __walk(true, &block)
  end

  def children = __names(true)
  def read = __read(__index)
  def path = @__path&.dup
  alias to_path path

  def pos=(at)
    seek(at)
    at
  end

  def close = __close
  def chdir(&block) = Dir.fchdir(fileno, &block)
  def inspect = @__path ? "#<#{self.class}:#{@__path}>" : to_s
end
