# Terminals, after ext/io/console/console.c. The settings of one are a string of bytes that c/os.c reads and changes.
RubyVM::FrozenCore.built_in["io/console"] = lambda do
  class IO
    RAW = 0
    COOKED = 1
    NO_ECHO = 3
    ECHO = 4
    private_constant :RAW, :COOKED, :NO_ECHO, :ECHO

    class ConsoleMode
      VERSION = "0.7.1"

      def self.__made(bytes)
        made = allocate
        made.__bytes = bytes
        made
      end

      attr_accessor :__bytes

      def initialize_copy(other)
        @__bytes = other.__bytes
        self
      end
      private :initialize_copy

      def echo=(flag)
        @__bytes = IO.__termios_edit(@__bytes, flag ? ECHO : NO_ECHO, -1, -1, 0)
      end

      def raw!(...)
        @__bytes = IO.__raw(@__bytes, IO.__raw_options(...))
        self
      end

      def raw(...) = self.class.__made(IO.__raw(@__bytes, IO.__raw_options(...)))
    end

    class << self
      # What raw mode takes: how many bytes to wait for, how long, and whether the keys for signals still work.
      def __raw_options(min: nil, time: nil, intr: nil)
        unless intr.nil? || intr == true || intr == false
          raise ArgumentError, "true or false expected as intr: #{intr}"
        end
        return nil if min.nil? && time.nil? && intr.nil?

        [min.nil? ? 1 : Integer.__int32(min), time.nil? ? 0 : Integer.__int32(time * 10), intr ? 1 : 0]
      end

      def __raw(bytes, options) = __termios_edit(bytes, RAW, *(options || [-1, -1, 0]))

      def console(*args)
        name, *rest = args
        raise TypeError, "wrong argument type #{Errno.__type(name)} (expected Symbol)" unless args.empty? || Symbol === name

        owner = equal?(IO) ? File : self
        if (open = owner.__console) && open.closed? then owner.__console = open = nil
        end
        if name == :close && rest.empty?
          open&.close
          owner.__console = nil
          return nil
        end
        unless open
          begin
            open = owner.new("/dev/tty", File::RDWR)
          rescue SystemCallError
            return nil
          end
          open.sync = true
          owner.__console = open
        end
        name ? open.__send__(*args) : open
      end

      attr_accessor :__console

      def default_console_size = [ENV["LINES"].to_i.nonzero? || 25, ENV["COLUMNS"].to_i.nonzero? || 80]

      def console_size
        console.winsize
      rescue NoMethodError
        default_console_size
      end
    end

    # Changes the settings of both ends for as long as the block runs.
    def __with_mode(change)
      kept = []
      error = nil
      [self, __out].uniq(&:fileno).each do |io|
        old = io.__termios(nil)
        io.__termios(change.(old))
        kept << [io, old]
      rescue SystemCallError => e
        error = e.errno
      end
      Errno.__fail(error) if kept.empty?
      begin
        yield self
      ensure
        kept.each { |io, old| io.__termios(old) unless io.closed? }
      end
    end

    def __set_mode(change)
      error = nil
      done = false
      [self, __out].uniq(&:fileno).each do |io|
        io.__termios(change.(io.__termios(nil)))
        done = true
      rescue SystemCallError => e
        error = e
      end
      raise error unless done

      self
    end

    def raw(...)
      options = IO.__raw_options(...)
      __with_mode(->(old) { IO.__raw(old, options) }) { yield self }
    end

    def raw!(...)
      options = IO.__raw_options(...)
      __set_mode(->(old) { IO.__raw(old, options) })
    end

    def cooked(&block) = __with_mode(->(old) { IO.__termios_edit(old, COOKED, -1, -1, 0) }, &block)
    def cooked! = __set_mode(->(old) { IO.__termios_edit(old, COOKED, -1, -1, 0) })
    def noecho(&block) = __with_mode(->(old) { IO.__termios_edit(old, NO_ECHO, -1, -1, 0) }, &block)

    def getch(...)
      options = IO.__raw_options(...)
      __with_mode(->(old) { IO.__raw(old, options) }) { getc }
    end

    def echo=(flag)
      __set_mode(->(old) { IO.__termios_edit(old, flag ? ECHO : NO_ECHO, -1, -1, 0) })
    end

    def echo? = IO.__termios_echo(__termios(nil))
    def console_mode = ConsoleMode.__made(__termios(nil))

    def console_mode=(mode)
      raise TypeError, "wrong argument type #{Errno.__type(mode)} (expected console-mode)" unless ConsoleMode === mode

      __set_mode(->(_) { mode.__bytes })
    end

    def winsize = __out.__winsize(nil)

    def winsize=(size)
      size = Array(size)
      raise ArgumentError, "wrong number of arguments (given #{size.size}, expected 2 or 4)" unless size.size == 2 || size.size == 4

      __out.__winsize([*size, nil, nil].first(4).map { |n| n.nil? ? 0 : Process.__unsigned(n) & 0xffff })
    end

    def iflush = __tty_flush(0)

    def oflush
      __out.__tty_flush(1)
      self
    end

    def ioflush
      out = __out
      if out.equal?(self) then __tty_flush(2)
      else
        __tty_flush(0)
        out.__tty_flush(1)
      end
      self
    end

    def beep
      __out.__syswrite("\a", false)
      self
    end

    # ---------- the cursor and the screen ----------

    def __say(text)
      write(text)
      self
    end

    def goto(row, column) = __say("\e[#{Process.__unsigned(row) + 1};#{Process.__unsigned(column) + 1}H")
    def goto_column(column) = __say("\e[#{Process.__unsigned(column) + 1}G")

    def cursor
      answer = __with_mode(->(old) { IO.__raw(old, nil) }) { __ask_terminal("\e[6n") }
      return nil unless answer && answer.size == 3 && answer[2] == "R"

      [answer[0] - 1, answer[1] - 1]
    end

    # What a terminal says to a question: numbers and a letter.
    def __ask_terminal(question)
      __out.__syswrite(question, false)
      return nil unless getbyte == 27 && getbyte == 91

      found = []
      number = 0
      while (byte = getbyte)
        case byte
        when 59
          found << number
          number = 0
        when 48..57 then number = number * 10 + byte - 48
        else return found << number << byte.chr
        end
      end
      found << nil
    end

    def cursor=(position)
      position = Errno.__ary(position)
      raise ArgumentError, "expected 2D coordinate" if position.size != 2

      goto(*position)
    end

    def __move(count, forth, back)
      return self if count == 0

      write("\e[#{count.abs}#{count < 0 ? back : forth}")
      flush
      self
    end

    def cursor_up(count) = __move(-Integer.__int32(count), "B", "A")
    def cursor_down(count) = __move(Integer.__int32(count), "B", "A")
    def cursor_left(count) = __move(-Integer.__int32(count), "C", "D")
    def cursor_right(count) = __move(Integer.__int32(count), "C", "D")

    def __erase(mode, most, what, letter)
      unless mode.nil? || Integer === mode && Integer.__int32(mode).between?(0, most)
        raise ArgumentError, "wrong #{what} erase mode: #{mode}"
      end
      __say("\e[#{mode || 0}#{letter}")
    end

    def erase_line(mode) = __erase(mode, 2, "line", "K")
    def erase_screen(mode) = __erase(mode, 3, "screen", "J")

    def __scroll(count)
      count == 0 ? self : __say("\e[#{count.abs}#{count < 0 ? "T" : "S"}")
    end

    def scroll_forward(count) = __scroll(Integer.__int32(count))
    def scroll_backward(count) = __scroll(-Integer.__int32(count))

    def clear_screen
      erase_screen(2)
      goto(0, 0)
    end

    %i[pressed? check_winsize_changed].each do |name|
      define_method(name) { |*| raise NotImplementedError, "#{name}() function is unimplemented on this machine" }
    end

    def getpass(prompt = nil)
      out = __out
      out = $stderr if out.equal?(self) && equal?($stdin)
      IO.__getpass(prompt, out) { noecho(&:gets) }
    end

    class << self
      def __getpass(prompt, out)
        out.write(Process.__text(prompt)) unless prompt.nil?
        out.flush if out.respond_to?(:flush)
        begin
          line = yield
        ensure
          out.write("\n")
        end
        line&.chomp!
        line
      end
    end
  end
  IO.__readable.module_eval do
    def getch(*) = getc
    def getpass(prompt = nil) = IO.__getpass(prompt, self) { gets }
  end
end
RubyVM::FrozenCore.built_in["io/console/size"] = lambda do
  RubyVM::FrozenCore.__start("io/console")
  def IO.console_size
    console.winsize
  rescue NoMethodError
    default_console_size
  end

  def IO.default_console_size = [ENV["LINES"].to_i.nonzero? || 25, ENV["COLUMNS"].to_i.nonzero? || 80]
end
