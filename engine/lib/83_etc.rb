# What the system says about users, groups and itself, after ext/etc/etc.c.
module Etc
  VERSION = "1.4.3"
  IO.__constants(3).each { |name, value| const_set(name, value) }

  Passwd = Struct.new(:name, :passwd, :uid, :gid, :gecos, :dir, :shell)
  Group = Struct.new(:name, :passwd, :gid, :mem)
  Passwd.instance_variable_set(:@__group, false)
  Group.instance_variable_set(:@__group, true)

  # Going through all users or all groups.
  module Entries
    include Enumerable

    def each(&block)
      return to_enum(:each) unless block

      __go_through(&block)
      self
    end

    def __made(entry)
      return nil if entry.nil?
      return new(entry[0], entry[1], entry[-2], entry[2..-3]) if @__group

      name, passwd, gecos, dir, shell, uid, gid = entry
      new(name, passwd, uid, gid, gecos, dir, shell)
    end

    # The next one, the first again, or no more of them.
    def __next = __made(Process.__entry(@__group, 2, nil))
    def __rewind = Process.__entry(@__group, 3, nil)
    def __stop = Process.__entry(@__group, 4, nil)

    def __go_through
      raise "parallel #{@__group ? "group" : "passwd"} iteration" if @__busy

      @__busy = true
      begin
        __rewind
        while (entry = __next)
          yield entry
        end
      ensure
        __stop
        @__busy = false
      end
    end

    def __named(name)
      name = Process.__text(name)
      __made(Process.__entry(@__group, 1, name)) or raise ArgumentError, "can't find #{@__group ? "group" : "user"} for #{name}"
    end

    def __numbered(id)
      id = Process.__unsigned(id)
      __made(Process.__entry(@__group, 0, id)) or raise ArgumentError, "can't find #{@__group ? "group" : "user"} for #{id}"
    end
  end
  private_constant :Entries
  Passwd.extend(Entries)
  Group.extend(Entries)

  class << self
    def getlogin = Process.__login
    def getpwnam(name) = Passwd.__named(name)
    def getpwuid(id = Process.uid) = Passwd.__numbered(id)
    def getpwent = Passwd.__next
    def setpwent = Passwd.__rewind
    def endpwent = Passwd.__stop
    def getgrnam(name) = Group.__named(name)
    def getgrgid(id = Process.gid) = Group.__numbered(id)
    def getgrent = Group.__next
    def setgrent = Group.__rewind
    def endgrent = Group.__stop

    def passwd(&block)
      return Passwd.__next unless block

      Passwd.__go_through(&block)
      nil
    end

    def group(&block)
      return Group.__next unless block

      Group.__go_through(&block)
      nil
    end

    def uname = %i[sysname nodename release version machine].zip(Process.__uname).to_h
    def nprocessors = Process.__cpus
    def sysconf(name) = Process.__config(0, Integer.__int32(name), 0)
    def confstr(name) = Process.__config(1, Integer.__int32(name), 0)
    def sysconfdir = "/etc"
    # macOS gives each user a directory of their own.
    def systmpdir = const_defined?(:CS_DARWIN_USER_TEMP_DIR) && confstr(self::CS_DARWIN_USER_TEMP_DIR) || "/tmp"
  end
end

etc = Etc
Object.__send__(:remove_const, :Etc)
RubyVM::FrozenCore.built_in["etc"] = lambda do
  Object.const_set(:Etc, etc)
  class IO
    def pathconf(name) = Process.__config(2, Integer.__int32(name), fileno)
  end
end
