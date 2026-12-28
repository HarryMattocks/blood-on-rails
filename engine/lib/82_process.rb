# Other programs and what the system keeps about a process, after CRuby's process.c. The system calls are in
# src/process.blood and c/os_process.c.
module Process
  IO.__constants(1).each { |name, value| const_set(name, name.start_with?("RLIM_") && value < 0 ? value + (1 << 64) : value) }

  Tms = Struct.__new(:utime, :stime, :cutime, :cstime)

  # How a program ended or stopped.
  class Status
    singleton_class.undef_method(:new)

    class << self
      def wait(pid = -1, flags = 0) = Process.__await(Integer.__int32(pid), Integer.__int32(flags))

      def __made(pid, status, error = 0)
        made = Process.__fill(__alloc, pid, status)
        made.instance_variable_set(:@__error, error) if error != 0
        made
      end
    end

    def initialize_copy(_other) = Process.__fill(self, nil, nil)
    private :initialize_copy

    def __error = @__error || 0
    def __about(what) = Process.__about(to_i, what)
    def pid = Process.__field(self, 1)
    def to_i = Process.__field(self, 0)
    def ==(other) = equal?(other) || to_i == other
    def stopped? = __about(0) != 0
    def stopsig = stopped? ? __about(1) : nil
    def signaled? = __about(2) != 0
    def termsig = signaled? ? __about(3) : nil
    def exited? = __about(4) != 0
    def exitstatus = exited? ? __about(5) : nil
    def success? = exited? ? __about(5) == 0 : nil
    def coredump? = __about(6) != 0
    def to_s = "pid #{pid}#{__says}"
    def inspect = pid == 0 ? "#<#{self.class}: uninitialized>" : "#<#{self.class}: #{self}>"

    def __says
      text = +""
      text << " stopped#{__signal(stopsig)}" if stopped?
      text << __signal(termsig) if signaled?
      text << " exit #{exitstatus}" if exited?
      text << " (core dumped)" if coredump?
      text
    end

    def __signal(number) = (name = Signal.signame(number)) ? " SIG#{name} (signal #{number})" : " signal #{number}"

    def &(other)
      mask = Integer.__int32(other)
      raise ArgumentError, "negative mask value: #{mask}" if mask < 0

      __use_instead("&", case mask
                         when 0x80 then "Process::Status#coredump?"
                         when 0x7f then "Process::Status#signaled? or Process::Status#termsig"
                         when 0xff then "Process::Status#exited?, Process::Status#stopped? or Process::Status#coredump?"
                         when 0xff00 then "Process::Status#exitstatus or Process::Status#stopsig"
                         else "other Process::Status predicates"
                         end)
      to_i & mask
    end

    def >>(other)
      places = Integer.__int32(other)
      raise ArgumentError, "negative shift value: #{places}" if places < 0

      __use_instead(">>", case places
                          when 7 then "Process::Status#coredump?"
                          when 8 then "Process::Status#exitstatus or Process::Status#stopsig"
                          else "other Process::Status attributes"
                          end)
      to_i >> places
    end

    def __use_instead(name, other) = __deprecated("Process::Status##{name} is deprecated and will be removed in Ruby 3.4; use #{other} instead")
  end

  # The thread that Process.detach starts.
  class Waiter < Thread
    singleton_class.undef_method(:new)
    def pid = self[:pid]
  end

  # One program to run: what it is called with, and every option checked.
  class Plan__
    SHELL_WORDS = %w[! . : break case continue do done elif else esac eval exec exit export fi for if in readonly return set shift
                     then times trap unset until while].freeze
    # What bor_run could not do, by number.
    FAILED = [nil, "chdir", "dup2", "dup", "close", "setpgid", "setrlimit", "setuid", "setgid", "fcntl(F_SETFD)"].freeze
    STANDARD = { in: 0, out: 1, err: 2 }.freeze
    ONCE = %i[pgroup unsetenv_others chdir umask close_others uid gid exception].freeze

    attr_reader :name

    def initialize(args, shell: true, exception: false)
      @given = {}
      @limits = []
      @dups = []
      @closes = []
      @opens = []
      @children = []
      args = args.dup
      opts = args.empty? ? nil : Process.__options(args[-1])
      args.pop if opts
      env = args.empty? ? nil : Process.__options(args[0])
      args.shift if env
      raise ArgumentError, "wrong number of arguments (given 0, expected 1+)" if args.empty?

      if (pair = Array.try_convert(args[0]))
        raise ArgumentError, "wrong first argument" if pair.size != 2

        name = Process.__text(pair[0])
        args[0] = pair[1]
      end
      args.map! { |arg| Process.__text(arg) }
      alone = name.nil? && shell && args.size == 1
      name ||= args[0]
      add_all(opts) if opts
      env = change_env(env) if env
      if alone && (words = plain_words(name))
        name = words[0] || ""
        args = words
        alone = false
      end
      @name = name
      @args = args
      @shell = alone
      @program = alone ? "/bin/sh" : Process.__find(name, env && env[:path])
      raise ArgumentError, "exception option is not allowed" if @given.key?(:exception) && !exception

      stand_in
    end

    # The Ruby this engine stands in for is this engine too: started by its path, or as what a script names in its first line.
    def stand_in
      return unless !@shell && @program && (me = ENV["BOR_SELF"]) && (theirs = RubyVM::FrozenCore.__cruby)

      real = File.file?(@program) ? File.realpath(@program) : return
      if real == theirs then @program = me
      elsif File.readable?(real) && (first = File.open(real, "rb") { |file| file.read(256) }) && first.start_with?("#!")
        by, with = first[2..].lines.first.strip.split(/[ \t]+/, 2)
        return unless by&.start_with?("/") && File.file?(by) && File.realpath(by) == theirs

        @args = [me, *with, @program, *@args.drop(1)]
        @program = me
      end
    end

    # The words of a command that needs no shell, or nil.
    def plain_words(text)
      return nil if text.b.match?(/[*?{}\[\]<>()~&|\\$;'`"\n#]/n)

      first = text.b[/[^ \t]+/n]
      return nil if first && (first.split("/", 2)[0]&.include?("=") || SHELL_WORDS.include?(first))

      text.b.split(/[ \t]+/n).reject(&:empty?).map { |word| word.force_encoding(text.encoding) }
    end

    # Notes the changes, and which $PATH they give to look for the program in.
    def change_env(env)
      path = nil
      @env = []
      env.each do |key, value|
        key = Process.__text(key)
        raise ArgumentError, "environment name contains a equal : #{key}" if key.include?("=")

        value = Process.__text(value) unless value.nil?
        path = value if key == "PATH"
        @env << [key, value]
      end
      { path: path }
    end

    def add_all(opts)
      opts.each do |key, value|
        next if add(key, value)

        raise ArgumentError, "wrong exec option symbol: #{key}" if Symbol === key

        raise ArgumentError, "wrong exec option"
      end
    end

    # Takes the options that are about running programs, and gives back the others.
    def take(opts)
      left = opts.reject { |key, value| add(key, value) }
      left.empty? ? nil : left
    end

    def add(key, value)
      case key
      when Symbol
        if key.start_with?("rlimit_") && key == key.downcase && (type = Process.__limit_named(key.name.delete_prefix("rlimit_").upcase))
          limit(type, value)
          return true
        end
        if STANDARD.key?(key)
          redirect(STANDARD[key], value)
          return true
        end
        return false unless ONCE.include?(key)

        read = option(key, value)
        raise ArgumentError, "#{key} option specified twice" if @given.key?(key)

        @given[key] = read
      when Integer
        return false unless key.bit_length < 63

        redirect(key, value)
      when IO, Array then redirect(key, value)
      else return false
      end
      true
    end

    def option(key, value)
      case key
      when :pgroup
        return -1 unless value
        return 0 if value == true

        group = Integer.__int32(value)
        raise ArgumentError, "negative process group ID : #{group}" if group < 0

        group
      when :chdir then File.__path(value)
      when :umask then Process.__unsigned(value)
      when :uid
        UID.__may_change
        UID.from_name(value)
      when :gid
        GID.__may_change
        GID.from_name(value)
      else Process.__flag(value, key)
      end
    end

    def limit(type, value)
      if (pair = Array.try_convert(value))
        raise ArgumentError, "wrong exec rlimit option" unless pair.size.between?(1, 2)

        soft, hard = pair.map { |v| Process.__to_int(v) }
        hard ||= soft
      else soft = hard = Process.__to_int(value)
      end
      @limits << [type, soft, hard]
    end

    def descriptor(value)
      case value
      when Integer then fd = value
      when Symbol then fd = STANDARD[value]
      else
        if (io = IO.try_convert(value))
          io.fileno
          raise ArgumentError, "duplex IO redirection" unless io.equal?(io.__out)

          fd = io.fileno
        end
      end
      raise ArgumentError, "wrong exec redirect" if fd.nil?
      raise ArgumentError, "negative file descriptor" if fd < 0

      fd
    end

    def each_target(key) = Array === key ? key.each { |k| yield descriptor(k) } : yield(descriptor(key))

    def redirect(key, value)
      case value
      when Symbol
        if value == :close then each_target(key) { |fd| @closes << fd }
        elsif (from = STANDARD[value]) then each_target(key) { |fd| @dups << [fd, from] }
        else raise ArgumentError, "wrong exec redirect symbol: #{value}"
        end
      when Integer, IO
        from = Integer === value ? value : descriptor(value)
        each_target(key) { |fd| @dups << [fd, from] }
      when Array
        if value.size == 2 && value[0] == :child
          from = descriptor(value[1])
          each_target(key) { |fd| @children << [fd, from] }
        else
          path, flags, perm = value
          path = File.__path(path)
          flags = flags.nil? ? File::RDONLY : String === flags ? IO.__mode_of(flags, nil, nil)[1] : Process.__to_int(flags)
          file = [path, flags, perm.nil? ? 0o644 : Process.__to_int(perm)]
          each_target(key) { |fd| @opens << [fd, file] }
        end
      when String
        output = true
        Array === key ? key.each { |k| output &&= descriptor(k).between?(1, 2) } : output = descriptor(key).between?(1, 2)
        file = [File.__path(value), output ? File::WRONLY | File::CREAT | File::TRUNC : File::RDONLY, 0o644]
        each_target(key) { |fd| @opens << [fd, file] }
      else
        io = IO.try_convert(value) or raise ArgumentError, "wrong exec redirect action"
        redirect(key, io)
      end
    end

    # Where each descriptor of the child comes from: refuses the ones named twice and settles those that follow another.
    def settle
      from = {}
      note = lambda do |fd, value|
        raise ArgumentError, "fd #{fd} specified twice" if from[fd]

        from[fd] = value
      end
      @dups.each { |fd, _| note.(fd, true) }
      @closes.each { |fd| note.(fd, -1) }
      @children.each { |fd, source| note.(fd, source) }
      @children.each do |pair|
        source = last = pair[1]
        value = from[last]
        depth = 0
        while Integer === value && value >= 0
          last = value
          value = from[value]
          raise ArgumentError, "cyclic child fd redirection from #{source}" if @children.size < depth

          depth += 1
        end
        raise ArgumentError, "child fd #{source} is not redirected" unless value == true
        next if source == last

        pair[1] = last
        from[pair[0]] = last
        while Integer === (value = from[source])
          from[source] = last
          source = value
        end
      end
      [*@dups, *@closes.map { |fd| [fd] }, *@children].flatten.max || -1
    end

    def dup_to(fd, from) = @dups << [fd, from]

    # In a session of its own, on a terminal, as far as it was not sent elsewhere.
    def on_terminal(file)
      3.times { |fd| dup_to(fd, file) unless @dups.any? { |to, _| to == fd } }
      @given[:pgroup] = -2
    end

    # Runs it, in our place or as a child, and gives the child's number. On failure gives the error's number below 0 and
    # what failed, and `$?` tells about the child that tried.
    def run(in_place = false)
      opened = []
      @opens.each do |fd, file|
        opened << (file[3] ||= open_file(*file))
        @dups << [fd, file[3]]
      end
      highest = settle
      env = nil
      if @env || @given[:unsetenv_others]
        env = @given[:unsetenv_others] ? {} : ENV.to_h
        @env&.each { |key, value| value.nil? ? env.delete(key) : env[key] = value }
      end
      args = @shell ? ["sh", "-c", @name] : @args
      program = @program unless @shell && @name.b.match?(/\A[ \t\n]*\z/n)
      dir = @given[:chdir]
      text = "".b
      [program || "", dir || "", *args].each { |s| text << s.b << "\0" }
      env&.each { |key, value| text << key.b << "=" << value.b << "\0" }
      limits = @limits.map { |type, soft, hard| [type, Process.__limit_value(soft), Process.__limit_value(hard)] }
      numbers = [in_place ? 1 : 0, @shell ? 1 : 0, @given[:pgroup] || -1, @given[:umask] || -1, @given[:close_others] ? 1 : 0, highest,
                 @given[:uid] || -1, @given[:gid] || -1, dir ? 1 : 0, env ? 1 : 0, program ? 1 : 0, args.size, env ? env.size : 0,
                 limits.size, @dups.size, @closes.size, @children.size, *limits.flatten, *@dups.flatten, *@closes, *@children.flatten]
      unless in_place
        $stdout.flush
        $stderr.flush
      end
      pid, where, child = Process.__run(numbers, text)
      Process.__last(Status.__made(child, 127 << 8)) if child > 0
      [pid, FAILED[where]]
    ensure
      opened&.uniq&.each { |fd| Process.__close(fd) }
    end

    def open_file(path, flags, perm)
      IO.sysopen(path, flags, perm)
    rescue SystemCallError => e
      raise SystemCallError.__new(path, e.errno), cause: nil
    end

    def fail(number, what)
      raise SystemCallError.__new(what == "chdir" ? @given[:chdir] : what || @name, number)
    end

    def raises? = @given[:exception]
  end

  class << self
    # The hash among the arguments, if it is one: a text or a list is not asked.
    def __options(x) = String === x || Array === x ? nil : Hash.try_convert(x)
    def __plan(args, **opts) = Plan__.__new(args, **opts)

    def __flag(value, name)
      return false if value.nil?
      raise ArgumentError, "expected true or false as #{name}: #{value.inspect}" unless value == true || value == false

      value
    end

    def __to_int(value) = Integer === value ? value : Integer.__int(value)

    def __unsigned(value)
      raise RangeError, "float #{"%-.10g" % value} out of range of integer" if Float === value && !(value.abs < 2.0**63)

      n = Integer.__int(value)
      raise RangeError, "integer #{n} too big to convert to `unsigned int'" if n > 0xffffffff
      raise RangeError, "integer #{n} too small to convert to `unsigned int'" if n < -0x80000000

      n & 0xffffffff
    end

    # `$?` of this thread.
    def __last(status)
      Thread.current.instance_variable_set(:@__status, status&.freeze)
    end

    # ---------- waiting ----------

    def __await(pid, flags)
      if flags & 1 == 0 && (scheduler = Fiber.current_scheduler) && scheduler.respond_to?(:process_wait)
        return scheduler.process_wait(pid, flags)
      end

      got = __wait(pid, flags)
      return nil if got.nil?

      Array === got ? Status.__made(got[0], got[1]) : Status.__made(-1, 0, got)
    end

    # Waits and sets `$?`. Gives the child's number, 0 when there is nothing yet, or -1 and the error's number.
    def __waited(pid, flags)
      status = __await(pid, flags)
      return 0 if status.nil?

      __last(status) if status.pid > 0
      return status.pid, status.__error
    end

    def __wait_for(pid, flags = 0)
      __last(nil)
      __waited(pid, flags)
    end

    def last_status = $?

    # ---------- starting ----------

    def exec(...) = Kernel.exec(...)
    def spawn(...) = Kernel.spawn(...)
    def fork(&block) = Kernel.fork(&block)
    def exit(...) = Kernel.exit(...)
    def exit!(...) = Kernel.exit!(...)
    def abort(...) = Kernel.abort(...)

    # Programs replace this one to hear about every fork.
    def _fork
      $stdout.flush
      $stderr.flush
      pid = __fork
      Thread.current.__alone if pid == 0
      pid
    end
  end

  module_function

  def wait(pid = -1, flags = nil)
    pid = Integer.__int32(pid)
    flags = flags.nil? ? 0 : Process.__unsigned(flags)
    got, error = Process.__waited(pid, flags)
    Errno.__fail(error) if got < 0
    return got unless got == 0

    Process.__last(nil)
    nil
  end
  alias waitpid wait
  module_function :waitpid

  def wait2(pid = -1, flags = nil) = (got = Process.wait(pid, flags)) && [got, $?]
  alias waitpid2 wait2
  module_function :waitpid2

  def waitall
    Process.__last(nil)
    found = []
    while true
      pid, error = Process.__waited(-1, 0)
      if pid < 0
        return found if error == Errno::ECHILD::Errno

        Errno.__fail(error)
      end
      found << [pid, $?]
    end
  end

  def detach(pid)
    pid = Integer.__int32(pid)
    Waiter.start do
      nil while Process.__waited(pid, 0)[0] == 0
      $?
    end.tap { |waiter| waiter[:pid] = pid }
  end

  def kill(*args)
    raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 2+)" if args.size < 2

    signal, *pids = args
    if Integer === signal then number = Integer.__int32(signal)
    else
      unless Symbol === signal || String === signal
        name = String.try_convert(signal)
        raise ArgumentError, "bad signal type #{signal.class}" if name.nil?

        signal = name
      end
      name = signal.to_s
      raise ArgumentError, "signal name with null byte" if name.include?("\0")

      group = name.start_with?("-")
      name = name.delete_prefix("-") if group
      name = name.delete_prefix("SIG")
      raise ArgumentError, "unsupported signal `SIG#{name}'" if name.start_with?("-")

      number, = Signal.__named(name)
      number = -number if group
    end
    mine = Thread.current == Thread.main
    pids.each do |pid|
      pid = Integer.__int32(pid)
      # A signal to ourselves is here before this returns.
      if number < 0 then Process.__call(9, -pid, -number, 0, nil)
      elsif number > 64 && mine && pid == Process.pid then next
      elsif number != 0 && mine && pid == Process.pid && ![4, 7, 8, 9, 11, 19].include?(number) then Process.__call(24, number, Signal.__alone?(number) ? 1 : 0, 0, nil)
      else Process.__call(9, pid, number, 0, nil)
      end
    end
    Thread.current.__interrupts(false)
    pids.size
  end

  # ---------- about processes ----------

  def pid = Process.__id
  def ppid = Process.__call(0, 0, 0, 0, nil)
  def getpgrp = Process.__call(1, 0, 0, 0, nil)
  def setpgrp = Process.__call(2, 0, 0, 0, nil)
  def getpgid(pid) = Process.__call(3, Integer.__int32(pid), 0, 0, nil)
  def setpgid(pid, group) = Process.__call(4, Integer.__int32(pid), Integer.__int32(group), 0, nil)
  def getsid(pid = 0) = Process.__call(5, Integer.__int32(pid), 0, 0, nil)
  def setsid = Process.__call(6, 0, 0, 0, nil)
  def getpriority(kind, id) = Process.__call(7, Integer.__int32(kind), Integer.__int32(id), 0, nil)

  def setpriority(kind, id, priority)
    Process.__call(8, Integer.__int32(kind), Integer.__int32(id), Integer.__int32(priority), nil)
  end

  def times = Tms.__new(*Process.__times.map { |ns| (ns / 1_000_000_000).to_f + ns % 1_000_000_000 / 1000 / 1e6 })

  def warmup
    ObjectSpace.__know_strings
    GC.compact
    Process.__trim
    true
  end

  def daemon(nochdir = (none = true; false), noclose = false)
    Process.__flag(noclose, "noclose")
    Process.__flag(nochdir, "nochdir") unless none
    Signal.__quit(0) if Process._fork != 0

    begin
      setsid
    rescue Errno::EPERM
      nil
    end
    Dir.chdir("/") unless nochdir
    Process.__use_null unless noclose
    0
  end

  def argv0 = Process.__argv0

  def setproctitle(title)
    title = String.__given(title)
    Process.__title(title)
    title
  end

  # ---------- limits ----------

  def getrlimit(resource) = Process.__limit(Process.__limit_type(resource), nil, nil).map { |n| n < 0 ? n + (1 << 64) : n }

  def setrlimit(resource, soft, hard = nil)
    hard = soft if hard.nil?
    soft = Process.__limit_value(soft)
    hard = Process.__limit_value(hard)
    Process.__limit(Process.__limit_type(resource), soft, hard)
    nil
  end

  class << self
    def __limit_named(name) = name.match?(/\A[A-Z]+\z/) && const_defined?(name = :"RLIMIT_#{name}", false) ? const_get(name, false) : nil

    def __limit_type(resource)
      name = Symbol === resource ? resource.name : String.try_convert(resource)
      return Integer.__int32(resource) if name.nil?

      name = __text(name)
      __limit_named(name) or raise ArgumentError, "invalid resource name: #{resource}"
    end

    # As the signed number that the same 64 bits make.
    def __limit_value(value)
      name = Symbol === value ? value.name : String.try_convert(value)
      if name.nil?
        n = Integer.__int(value)
        raise RangeError, "bignum too big to convert into `unsigned long'" if n >= 1 << 64 || n < -(1 << 63)
      else
        name = __text(name)
        raise ArgumentError, "invalid resource value: #{value}" unless %w[INFINITY SAVED_MAX SAVED_CUR].include?(name)

        n = const_get(:"RLIM_#{name}")
      end
      n >= 1 << 63 ? n - (1 << 64) : n
    end
  end

  # ---------- users and groups ----------

  # What UID and GID have in common. The numbers are those of bor_process.
  # What both have as methods of their own.
  Ids__ = proc do
    def rid = __id_of(0)
    def eid = __id_of(1)
    def re_exchangeable? = true
    def sid_available? = true

    def __may_change
      raise "can't handle #{name[-3..]} while evaluating block given to #{name}.switch method" if @__inside
    end

    def __saved = @__saved ||= @__first
    def __set(op, a, b = 0, c = 0) = Process.__call(op + (equal?(GID) ? 1 : 0), a, b, c, nil)
    # All three at once, where the system can.
    def __three? = Process.__three?
    def __real_effective(real, effective) = __set(14, real, effective)

    def __set_real(id)
      __may_change
      id = from_name(id)
      __three? ? __set(16, id, -1, -1) : __real_effective(id, -1)
    end

    def __set_effective(id) = __three? ? __set(16, -1, id, -1) : __real_effective(-1, id)

    def from_name(name)
      text = String.try_convert(name) unless Integer === name
      return Process.__unsigned(name) if text.nil?

      entry = Process.__entry(equal?(GID), 1, Process.__text(text)) or
        raise ArgumentError, "can't find #{equal?(GID) ? "group" : "user"} for #{text}"
      entry[-2]
    end

    def change_privilege(given)
      __may_change
      id = from_name(given)
      root = Process.euid == 0
      if __three?
        if root then __set(16, id, id, id)
        else __set(16, rid == id ? -1 : id, eid == id ? -1 : id, __saved == id ? -1 : id)
        end
      elsif root then __set(10, id)
      elsif __saved == id then __real_effective(rid == id ? -1 : id, eid == id ? -1 : id)
      elsif rid != id then __real_effective(id, eid == id ? -1 : id)
      elsif eid != id
        __real_effective(eid, id)
        @__saved = id
        __real_effective(id, -1)
      else
        __real_effective(-1, __saved)
        __real_effective(__saved, id)
        @__saved = id
        __real_effective(id, -1)
      end
      @__saved = id
      given
    end

    def __grant(id)
      __may_change
      real = rid
      if __three?
        __set(16, -1, id, real == id ? -1 : id)
        @__saved = id if real != id
      else
        __real_effective(-1, id)
        if real != id
          __real_effective(id, real)
          __real_effective(real, id)
          @__saved = id
        end
      end
      id
    end

    def grant_privilege(id)
      __grant(from_name(id))
      id
    end

    alias eid= grant_privilege

    def re_exchange
      __may_change
      real = rid
      effective = eid
      __three? ? __set(16, effective, real, real) : __real_effective(effective, real)
      @__saved = real
    end

    def switch
      __may_change
      real = rid
      effective = eid
      if real != effective
        __set_effective(real)
        back = __saved
        made = effective
      elsif effective != __saved
        __set_effective(__saved)
        back = effective
        made = real
      else raise Errno::EPERM
      end
      return made unless block_given?

      begin
        @__inside = true
        yield
      ensure
        @__inside = false
        __grant(back)
      end
    end
  end

  module UID
    singleton_class.class_eval(&Ids__)
    def self.__id_of(which) = Process.__user_id(which)
    @__first = Process.__user_id(1)
  end

  module GID
    singleton_class.class_eval(&Ids__)
    def self.__id_of(which) = Process.__user_id(which + 2)
    @__first = Process.__user_id(3)
  end

  def uid = UID.rid
  def euid = UID.eid
  def gid = GID.rid
  def egid = GID.eid

  def uid=(id)
    UID.__set_real(id)
  end

  def gid=(id)
    GID.__set_real(id)
  end

  def euid=(id)
    UID.__may_change
    UID.__set_effective(UID.from_name(id))
  end

  def egid=(id)
    GID.__may_change
    GID.__set_effective(GID.from_name(id))
  end
  module_function :uid, :euid, :gid, :egid, :uid=, :gid=, :euid=, :egid=

  @__max_groups = [65536, __config(0, IO.__constants(3).to_h["SC_NGROUPS_MAX"], 0) || 65536].min

  def groups = Process.__groups
  def maxgroups = Process.__max_groups

  def maxgroups=(count)
    count = Integer.__int32(count)
    raise ArgumentError, "maxgroups #{count} should be positive" if count <= 0

    Process.__max_groups = count
  end

  def groups=(ids)
    raise TypeError, "wrong argument type #{Errno.__type(ids)} (expected Array)" unless Array === ids
    raise ArgumentError, "too many groups, #{Process.maxgroups} max" if ids.size > Process.maxgroups

    Process.__set_groups(ids.map { |id| GID.from_name(id) })
  end

  def initgroups(user, group)
    Process.__init_groups(Process.__text(user), GID.from_name(group))
    Process.groups
  end

  class << self
    attr_reader :__max_groups

    def __max_groups=(count)
      @__max_groups = [count, 65536].min
    end

    attr_accessor :__argv0
  end
  @__argv0 = __script.freeze

  # The system's own calls, one to one.
  module Sys
    module_function

    def getuid = UID.rid
    def geteuid = UID.eid
    def getgid = GID.rid
    def getegid = GID.eid

    { setuid: 10, seteuid: 12, setreuid: 14, setresuid: 16, setruid: 21 }.each do |name, op|
      [[name, op, UID], [name.name.sub("uid", "gid").to_sym, op == 21 ? 22 : op + 1, GID]].each do |called, number, ids|
        count = name.start_with?("setre") ? name.start_with?("setres") ? 3 : 2 : 1
        body = lambda do |a, b = 0, c = 0|
          ids.__may_change
          Process.__call(number, *[a, b, c].each_with_index.map { |id, i| i < count ? ids.from_name(id) : 0 }, nil)
          nil
        end
        case count
        when 1 then define_method(called) { |a| body.(a) }
        when 2 then define_method(called) { |a, b| body.(a, b) }
        else define_method(called) { |a, b, c| body.(a, b, c) }
        end
        module_function called
      end
    end

    def issetugid = Process.__call(20, 0, 0, 0, nil) != 0
    module_function :issetugid
  end
  # What this system does not have answers as CRuby's functions of that kind do.
  missing = Process.__three? ? %i[setruid setrgid issetugid] : %i[setresuid setresgid]
  missing.each do |name|
    Sys.define_method(name) { |*| raise NotImplementedError, "#{name}() function is unimplemented on this machine" }
    Sys.__send__(:module_function, name)
  end
end

class Thread
  # After a fork: this thread is the only one left, and the main one.
  def __alone
    ObjectSpace.each_object(Thread) { |t| t.__gone unless t.equal?(self) }
    # Nobody else waits any more.
    [Queue, ConditionVariable].each { |c| ObjectSpace.each_object(c, &:__alone) }
    @__first_fiber = Fiber.current
    @__first_fiber.__take_prev
    # The child has random numbers of its own.
    Random.__start(Random, Random.new_seed)
    @__is_main = true
    @__id = 0
    $__main_thread = self
    Thread.__name_main(self)
  end

  def __gone
    @__done = true
    @__joiners = nil
    @__mutexes&.each_key { |m| m.__let_go(self) }
    @__mutexes = nil
  end
end

module Kernel
  private

  # Ends the program in a child that a fork left inside a block or another thread.
  def __end_child(error)
    status, signal = __finish(error)
    ObjectSpace.__finalize_all
    Process.__end(signal ? -signal : status & 255)
  end

  def fork
    pid = Integer.__int32(Process._fork)
    return pid unless pid == 0
    return nil unless block_given?

    error = nil
    ended = false
    begin
      yield
      ended = true
    rescue Exception => e
      error = e
      ended = true
    ensure
      # A jump out of the block has nowhere to go here.
      unless ended
        jump = __jump
        at = caller(0, 1).first[/\A.*:\d+/]
        __run_exits(nil)
        $stderr.write("#{at}:in `fork': unexpected #{jump}\n")
        Process.__end(1)
      end
    end
    __end_child(error)
  end

  def exec(*args)
    plan = Process.__plan(args)
    number, what = plan.run(true)
    plan.fail(-number, what)
  end

  def spawn(*args)
    plan = Process.__plan(args)
    pid, what = plan.run
    pid < 0 ? plan.fail(-pid, what) : pid
  end

  def system(*args)
    plan = Process.__plan(args, exception: true)
    Process.__last(nil)
    pid, = plan.run
    if pid < 0
      return nil unless plan.raises?

      raise SystemCallError.__new(plan.name, -pid)
    end
    status = Process.__await(pid, 0)
    raise TypeError, "wrong argument type #{Errno.__type(status)} (expected Process::Status)" unless Process::Status === status

    Process.__last(status)
    return true if status.to_i == 0

    if status.__error != 0
      plan.raises? ? raise(SystemCallError.__new(plan.name, status.__error)) : nil
    elsif plan.raises? then raise RuntimeError, "Command failed with#{status.__says}: #{plan.name}"
    else false
    end
  end

  def `(command)
    command = Process.__text(command)
    Process.__last(nil)
    io = IO.popen(command)
    io.read
  ensure
    io&.close
  end
end

class IO
  class << self
    def popen(*args, &block)
      opts = args.size > 1 ? Process.__options(args[-1]) : nil
      args.pop if opts
      env = args.size > 1 ? Process.__options(args[0]) : nil
      args.shift if env
      unless args.size.between?(1, 2)
        extra = opts ? 1 : 0
        raise ArgumentError, "wrong number of arguments (given #{args.size + extra}, expected #{1 + extra}..#{2 + extra})"
      end

      command, mode = args
      if (words = Array.try_convert(command)) then plan = Process.__plan(words, shell: false)
      else
        command = Process.__text(command)
        plan = Process.__plan([command]) unless command == "-"
      end
      if plan
        opts = plan.take(opts) if opts
        plan.change_env(env) if env
      end
      io = __popen(plan, mode, opts)
      return io.nil? ? __in_child(&block) : io unless block && io

      begin
        yield io
      ensure
        io.__close_pipe
      end
    end

    # Starts a program with pipes to its input, output or both. Nil in the child when it is a copy of this one.
    def __popen(plan, mode, opts)
      mode = mode.respond_to?(:to_int) ? Integer.__int(mode) : Process.__text(mode) unless mode.nil? || Integer === mode
      can, = __mode_of(mode, nil, opts)
      if can & WRITES__ != 0 then its_in, our_out = __pipe
      end
      if can & READS__ != 0 then our_in, its_out = __pipe
      end
      ends = [its_in, its_out].compact
      if plan
        plan.dup_to(0, its_in) if its_in
        plan.dup_to(1, its_out) if its_out
        pid, what = plan.run
        raise SystemCallError.__new(what || plan.name, -pid) if pid < 0
      else
        pid = Integer.__int32(Process._fork)
        if pid == 0
          Process.__become(0, its_in) if its_in
          Process.__become(1, its_out) if its_out
          ends.push(*our_in, *our_out)
          our_in = our_out = nil
          STDOUT.sync = STDERR.sync = true
          return nil
        end
      end
      made = __piped(our_in || our_out, our_in && our_out, mode, opts, pid)
      our_in = our_out = nil
      made
    ensure
      [*ends, our_in, our_out].each { |fd| Process.__close(fd) if fd }
    end

    def __in_child
      return nil unless block_given?

      begin
        yield nil
      rescue Exception
        nil
      end
      $stdout.flush
      $stderr.flush
      Signal.__quit(0)
    end
  end
end

module Process
  def clock_gettime(...) = Process.clock_gettime(...)
  def clock_getres(...) = Process.clock_getres(...)
  private :clock_gettime, :clock_getres
end

module Signal
  def list = Signal.list
  def signame(number) = Signal.signame(number)
  def trap(...) = Signal.trap(...)
  private :list, :signame, :trap
end
