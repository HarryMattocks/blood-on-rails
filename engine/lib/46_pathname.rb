# The part of Pathname that CRuby has in C. The rest is Ruby's own pathname.rb, which asks for this.
RubyVM::FrozenCore.built_in["pathname.so"] = lambda do
  class Pathname
    def initialize(path)
      path = path.to_path if !(String === path) && path.respond_to?(:to_path, true)
      path = Errno.__str(path)
      raise ArgumentError, "pathname contains null byte" if path.b.include?("\0")

      @path = path.dup
    end

    def freeze
      super
      __text.freeze
      self
    end

    def ==(other) = Pathname === other && __text == other.__text
    alias === ==
    alias eql? ==

    # A slash comes before anything else.
    def <=>(other)
      return nil unless Pathname === other

      __text.b.tr("/", "\0") <=> other.__text.b.tr("/", "\0")
    end

    def hash = __text.hash
    def to_s = __text.dup
    alias to_path to_s
    def inspect = "#<#{self.class}:#{__text}>"

    def sub(...) = self.class.__new(__text.sub(...))

    def sub_ext(ext)
      ext = Errno.__str(ext)
      path = __text
      old = File.extname(path)
      base = path.b
      # Slashes after the name go with the extension.
      base = base.byteslice(0, base.rindex(old.b)) if old.bytesize > 1
      self.class.__new(path.byteslice(0, base.bytesize) + ext)
    end

    def realpath(...) = self.class.__new(File.realpath(__text, ...))
    def realdirpath(...) = self.class.__new(File.realdirpath(__text, ...))
    def each_line(...) = File.foreach(__text, ...)
    def read(...) = File.read(__text, ...)
    def binread(...) = File.binread(__text, ...)
    def readlines(...) = File.readlines(__text, ...)
    def write(...) = File.write(__text, ...)
    def binwrite(...) = File.binwrite(__text, ...)
    def sysopen(...) = IO.sysopen(__text, ...)
    def open(...) = File.open(__text, ...)

    %i[atime birthtime ctime mtime ftype stat lstat extname].each do |name|
      define_method(name) { File.__send__(name, __text) }
    end
    %i[blockdev? chardev? executable? executable_real? exist? grpowned? directory? file? pipe? socket? owned? readable?
       world_readable? readable_real? setuid? setgid? size size? sticky? symlink? writable? world_writable? writable_real? zero?].each do |name|
      define_method(name) { FileTest.__send__(name, __text) }
    end

    def chmod(mode) = File.chmod(mode, __text)
    def lchmod(mode) = File.lchmod(mode, __text)
    def chown(user, group) = File.chown(user, group, __text)
    def lchown(user, group) = File.lchown(user, group, __text)
    def utime(atime, mtime) = File.utime(atime, mtime, __text)
    def lutime(atime, mtime) = File.lutime(atime, mtime, __text)
    def fnmatch(pattern, *flags) = File.fnmatch(pattern, __text, *flags)
    def fnmatch?(pattern, *flags) = File.fnmatch?(pattern, __text, *flags)
    def make_link(old) = File.link(old, __text)
    def make_symlink(old) = File.symlink(old, __text)
    def rename(to) = File.rename(__text, to)
    def truncate(length) = File.truncate(__text, length)

    def readlink = self.class.__new(File.readlink(__text))
    def basename(...) = self.class.__new(File.basename(__text, ...))
    def dirname = self.class.__new(File.dirname(__text))
    def expand_path(...) = self.class.__new(File.expand_path(__text, ...))
    def split = File.split(__text).first(2).map { |part| self.class.__new(part) }
    def empty? = FileTest.directory?(__text) ? Dir.empty?(__text) : FileTest.empty?(__text)

    def glob(pattern, flags = 0)
      return Dir.glob(pattern, flags, base: __text) { |name| yield self + name } if block_given?

      Dir.glob(pattern, flags, base: __text).map { |name| self + name }
    end

    def entries = Dir.entries(__text).map { |name| self.class.__new(name) }
    def mkdir(*mode) = Dir.mkdir(__text, *mode)
    def rmdir = Dir.rmdir(__text)
    def opendir(&block) = Dir.open(__text, &block)

    def each_entry
      return __to_enum(:each_entry) unless block_given?

      Dir.foreach(__text) { |name| yield self.class.__new(name) }
    end

    def unlink
      Dir.unlink(__text)
    rescue Errno::ENOTDIR
      File.unlink(__text)
    end
    alias delete unlink

    def __text
      String === @path ? @path : raise(TypeError, "unexpected @path")
    end

    class << self
      def glob(*args, **opts)
        return Dir.glob(*args, **opts) { |name| yield __new(name) } if block_given?

        Dir.glob(*args, **opts).map { |name| __new(name) }
      end

      def getwd = __new(Dir.getwd)
      alias pwd getwd
    end
  end

  module Kernel
    module_function def Pathname(path) = path.instance_of?(Pathname) ? path : Pathname.__new(path)
  end
end
