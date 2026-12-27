# Files by name, and what the system knows of them. Paths are taken apart in src/fs.blood.
class File < IO
  SEPARATOR = "/"
  Separator = SEPARATOR
  ALT_SEPARATOR = nil
  PATH_SEPARATOR = ":"

  module Constants
    IO.__constants(0).each { |name, value| const_set(name, value) }
    NULL = "/dev/null"
    FNM_NOESCAPE = 1
    FNM_PATHNAME = 2
    FNM_DOTMATCH = 4
    FNM_CASEFOLD = 8
    FNM_EXTGLOB = 16
    FNM_SYSCASE = 0
    FNM_SHORTNAME = 0
  end

  # Numbers that Blood gives for a file, in the order of bor_stat.
  class Stat
    include Comparable

    def initialize(path) = @__stat = File.__stat(File.path(path), true, "rb_stat_init")

    def initialize_copy(other)
      return self if equal?(other)

      Kernel.raise TypeError, "initialize_copy should take same class object" unless other.class == self.class

      @__stat = other.instance_variable_get(:@__stat)
      self
    end

    def self.__of(numbers)
      stat = allocate
      stat.instance_variable_set(:@__stat, numbers)
      stat
    end

    def <=>(other)
      return unless other.is_a?(self.class)

      theirs = other.__numbers
      [__numbers[12], __numbers[13]] <=> [theirs[12], theirs[13]]
    end

    def __numbers = @__stat || Kernel.raise(TypeError, "uninitialized File::Stat")

    def dev = __numbers[0]
    def ino = __numbers[1]
    def mode = __numbers[2]
    def nlink = __numbers[3]
    def uid = __numbers[4]
    def gid = __numbers[5]
    def rdev = __numbers[6]
    def size = __numbers[7]
    def blksize = __numbers[8]
    def blocks = __numbers[9]
    def atime = Time.at(__numbers[10], __numbers[11], :nsec)
    def mtime = Time.at(__numbers[12], __numbers[13], :nsec)
    def ctime = Time.at(__numbers[14], __numbers[15], :nsec)
    def birthtime = raise(NotImplementedError, "birthtime() function is unimplemented on this machine")
    def dev_major = __numbers[16]
    def dev_minor = __numbers[17]
    def rdev_major = __numbers[18]
    def rdev_minor = __numbers[19]

    def ftype
      case mode & 0o170000
      when 0o100000 then "file"
      when 0o040000 then "directory"
      when 0o020000 then "characterSpecial"
      when 0o060000 then "blockSpecial"
      when 0o010000 then "fifo"
      when 0o120000 then "link"
      when 0o140000 then "socket"
      else "unknown"
      end
    end

    def file? = mode & 0o170000 == 0o100000
    def directory? = mode & 0o170000 == 0o040000
    def chardev? = mode & 0o170000 == 0o020000
    def blockdev? = mode & 0o170000 == 0o060000
    def pipe? = mode & 0o170000 == 0o010000
    def symlink? = mode & 0o170000 == 0o120000
    def socket? = mode & 0o170000 == 0o140000
    def setuid? = mode & 0o4000 != 0
    def setgid? = mode & 0o2000 != 0
    def sticky? = mode & 0o1000 != 0
    def zero? = size == 0
    def size? = size == 0 ? nil : size
    def owned? = uid == File.__id(1)
    def grpowned? = File.__in_group?(gid)
    def world_readable? = mode & 4 != 0 ? mode & 0o777 : nil
    def world_writable? = mode & 2 != 0 ? mode & 0o777 : nil
    def readable? = __may?(4, 1)
    def readable_real? = __may?(4, 0)
    def writable? = __may?(2, 1)
    def writable_real? = __may?(2, 0)
    def executable? = __may?(1, 1)
    def executable_real? = __may?(1, 0)

    def inspect
      name = self.class.to_s
      return "#<#{name}: uninitialized>" unless @__stat

      "#<#{name} dev=0x#{dev.to_s(16)}, ino=#{ino}, mode=0#{mode.to_s(8)}, nlink=#{nlink}, uid=#{uid}, gid=#{gid}, " \
        "rdev=0x#{rdev.to_s(16)}, size=#{size}, blksize=#{blksize}, blocks=#{blocks}, " \
        "atime=#{atime.inspect}, mtime=#{mtime.inspect}, ctime=#{ctime.inspect}>"
    end

    private

    def __may?(bit, effective)
      user = File.__id(effective)
      return bit != 1 || mode & 0o111 != 0 if user == 0
      return mode & bit << 6 != 0 if uid == user
      return mode & bit << 3 != 0 if grpowned?

      mode & bit != 0
    end
  end

  class << self
    def stat(path) = Stat.__of(__stat(path(path), true, "rb_file_s_stat"))
    def lstat(path) = Stat.__of(__stat(path(path), false, "rb_file_s_lstat"))
    def ftype(path) = Stat.__of(__stat(path(path), false, "rb_file_s_ftype")).ftype
    def atime(path) = Time.at(*__stat(path, true, "rb_file_s_atime")[10, 2], :nsec)
    def mtime(path) = Time.at(*__stat(path, true, "rb_file_s_mtime")[12, 2], :nsec)
    def ctime(path) = Time.at(*__stat(path, true, "rb_file_s_ctime")[14, 2], :nsec)
    def birthtime(path) = Time.at(*__birth(path), :nsec)

    def unlink(*paths) = __paths(0, paths, 0, "apply2files")
    alias delete unlink

    def chmod(mode, *paths) = __paths(4, paths, Errno.__int(mode), "apply2files")
    def lchmod(mode, *paths) = raise(NotImplementedError, "lchmod() function is unimplemented on this machine")
    def chown(uid, gid, *paths) = __chown(paths, __owner(uid), __owner(gid), true)
    def lchown(uid, gid, *paths) = __chown(paths, __owner(uid), __owner(gid), false)
    def utime(atime, mtime, *paths) = __times(atime, mtime, paths, true)
    def lutime(atime, mtime, *paths) = __times(atime, mtime, paths, false)

    def rename(from, to) = __two(0, from, to)
    def link(from, to) = __two(1, from, to)
    def symlink(from, to) = __two(2, from, to)

    def truncate(path, length)
      length = Integer.__int(length)
      __paths(10, [path], length, "rb_file_s_truncate")
      0
    end

    def mkfifo(path, mode = 0o666)
      mode = Errno.__int(mode)
      __paths(3, [path], mode, "rb_file_s_mkfifo")
      0
    end

    def __owner(id) = id.nil? ? -1 : Integer.__int(id)

    # A time as seconds and nanoseconds.
    def __spec(time)
      unless Time === time
        Kernel.raise TypeError, "can't convert #{time.class} into time" unless time.respond_to?(:divmod)

        time = Time.at(time)
      end
      [time.to_i, time.nsec]
    end

    private

    def __times(atime, mtime, paths, follow)
      times = __spec(atime) + __spec(mtime) unless atime.nil? && mtime.nil?
      error, path = __utime(paths, times, follow)
      return paths.size unless error

      if times && error == Errno::EINVAL::Errno
        shown = [atime, mtime].compact.map(&:inspect).uniq.join(" or ")
        Kernel.raise SystemCallError.new("#{shown} for #{path}", error)
      end
      Errno.__fail(error, path, "apply2files")
    end
  end

  def path = @__path&.dup
  alias to_path path

  def lstat
    path = self.path
    return stat if path.nil?

    Stat.__of(File.__stat(path, false, "rb_file_lstat"))
  end

  def atime = stat.atime
  def mtime = stat.mtime
  def ctime = stat.ctime
  def birthtime = Time.at(*File.__birth(self), :nsec)

  def size
    __flush_writes
    stat.size
  end

  def chmod(mode) = __do(4, Errno.__int(mode), "rb_file_chmod")
  def chown(uid, gid) = __chown(File.__owner(uid), File.__owner(gid))
  def truncate(length) = __do(10, length, "rb_file_truncate")
end

class IO
  include File::Constants

  def stat = File::Stat.__of(File.__stat(self, true, "rb_io_stat"))
end

module Kernel
  private

  def test(*args)
    raise ArgumentError, "wrong number of arguments (given 0, expected 2..3)" if args.empty?

    command = String === args[0] && !args[0].empty? ? args[0].getbyte(0) : Errno.__int(args[0]) & 255
    name = command.chr
    wanted = case name
             when "b", "c", "d", "e", "f", "g", "G", "k", "l", "o", "O", "p", "r", "R", "s", "S", "u", "w", "W", "x", "X", "z", "M", "A", "C" then 1
             when "-", "=", "<", ">" then 2
             else
               raise ArgumentError, format('unknown command "\x%02X"', command) unless (32..126).cover?(command)

               raise ArgumentError, "unknown command '#{"\\" if name == "'" || name == "\\"}#{name}'"
             end
    raise ArgumentError, "wrong number of arguments (given #{args.size}, expected #{wanted + 1})" if args.size != wanted + 1

    args[1..].each { |path| File.path(path) unless IO === path }
    path, other = args[1], args[2]
    case name
    when "b" then File.blockdev?(path)
    when "c" then File.chardev?(path)
    when "d" then File.directory?(path)
    when "e" then File.exist?(path)
    when "f" then File.file?(path)
    when "g" then File.setgid?(path)
    when "G" then File.grpowned?(path)
    when "k" then File.sticky?(path)
    when "l" then File.symlink?(path)
    when "o" then File.owned?(path)
    when "O" then !!File.__stat(path, true, nil)&.then { |stat| stat[4] == File.__id(0) }
    when "p" then File.pipe?(path)
    when "r" then File.readable?(path)
    when "R" then File.readable_real?(path)
    when "s" then File.size?(path)
    when "S" then File.socket?(path)
    when "u" then File.setuid?(path)
    when "w" then File.writable?(path)
    when "W" then File.writable_real?(path)
    when "x" then File.executable?(path)
    when "X" then File.executable_real?(path)
    when "z" then File.zero?(path)
    when "A" then Time.at(*File.__stat(path, true, "rb_f_test")[10, 2], :nsec)
    when "M" then Time.at(*File.__stat(path, true, "rb_f_test")[12, 2], :nsec)
    when "C" then Time.at(*File.__stat(path, true, "rb_f_test")[14, 2], :nsec)
    when "-" then File.identical?(path, other)
    else
      mine = File.__stat(path, true, nil) or return false
      theirs = File.__stat(other, true, nil) or return false
      (mine[12, 2] <=> theirs[12, 2]) == { "=" => 0, "<" => -1, ">" => 1 }[name]
    end
  end
end
