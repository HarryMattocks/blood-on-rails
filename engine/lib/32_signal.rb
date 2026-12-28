# Signals, after CRuby's signal.c.
module Signal
  LIST__ = { "EXIT" => 0, "HUP" => 1, "INT" => 2, "QUIT" => 3, "ILL" => 4, "TRAP" => 5, "ABRT" => 6, "IOT" => 6, "FPE" => 8, "KILL" => 9,
           "BUS" => 7, "SEGV" => 11, "SYS" => 31, "PIPE" => 13, "ALRM" => 14, "TERM" => 15, "URG" => 23, "STOP" => 19, "TSTP" => 20,
           "CONT" => 18, "CHLD" => 17, "CLD" => 17, "TTIN" => 21, "TTOU" => 22, "IO" => 29, "XCPU" => 24, "XFSZ" => 25, "VTALRM" => 26,
           "PROF" => 27, "WINCH" => 28, "USR1" => 10, "USR2" => 12, "PWR" => 30, "POLL" => 29 }.freeze
  RESERVED__ = [4, 7, 8, 11, 26].freeze
  # The signals that raise in the main thread unless trapped.
  RAISING__ = [1, 2, 3, 14, 15, 10, 12].freeze
  # What the program gave for each signal: nil and true as in CRuby, :exit, or something to call. No entry: the default.
  @commands = {}

  class << self
    def list = LIST__.dup

    def signame(number)
      number = Integer.__int32(number)
      LIST__.each { |name, n| return name.dup if n == number }
      nil
    end

    # The number of a signal's name, and the name with SIG in front.
    def __named(given, exit = false)
      unless Symbol === given || String === given
        text = String.try_convert(given)
        raise ArgumentError, "bad signal type #{given.class}" if text.nil?

        given = text
      end
      text = given.to_s
      raise ArgumentError, "signal name with null byte" if text.include?("\0")
      raise ArgumentError, "negative signal name: #{text}" if text.start_with?("-")

      name = text.delete_prefix("SIG")
      number = LIST__[name]
      raise ArgumentError, "unsupported signal `SIG#{name}'" if number.nil? || number == 0 && !exit

      [number, "SIG#{name}"]
    end

    def trap(signal, command = (none = true; nil), &block)
      if Integer === signal
        number = signal
        raise ArgumentError, "invalid signal number (#{number})" if number < 0 || number > 64
      else number, = __named(signal, true)
      end
      raise ArgumentError, "can't trap reserved signal: SIG#{signame(number)}" if RESERVED__.include?(number)

      how = 2
      if none
        raise ArgumentError, "tried to create Proc object without a block" unless block

        command = Ractor.__here_only? ? block : Ractor.__isolated(block, "isolate a Proc", false)
      elsif command.nil? then how = 1
      else
        text = Symbol === command ? command.name : String.try_convert(command)
        case text
        when nil then nil
        when "", "SIG_IGN", "IGNORE" then how, command = 1, true
        when "SIG_DFL", "DEFAULT" then how, command = __usual(number), :default
        when "SYSTEM_DEFAULT" then how, command = 0, :default
        when "EXIT" then command = :exit
        else command = text
        end
      end
      was = number == 0 ? -1 : __set(number, how)
      raise Errno::EINVAL, "SIG#{signame(number) || number}" if was < 0 && number != 0

      old = @commands.fetch(number, :default)
      command == :default ? @commands.delete(number) : @commands[number] = command
      case old
      when :default, true then { 0 => "SYSTEM_DEFAULT", 1 => "IGNORE", 2 => "DEFAULT" }[was]
      when :exit then "EXIT"
      else old
      end
    end

    # What CRuby itself does with a signal the program leaves alone.
    def __usual(number) = RAISING__.include?(number) || number == 17 ? 2 : number == 13 || number == 31 ? 3 : 0

    # Whether the program left a signal alone.
    def __alone?(number) = !@commands.key?(number)

    # Take the signals over as the ruby command does. Those the parent process had ignored stay so.
    def __begin
      [*RAISING__, 13, 31, 17].each { |number| __set(number, 1) if __set(number, __usual(number)) == 1 }
    end

    # Run the handlers of the signals that have come in. Only the main thread does.
    def __deliver
      bits = __take
      number = 0
      while bits != 0
        number += 1
        next if bits[number] == 0

        bits ^= 1 << number
        # What is left waits for this one's handler, whichever way that ends.
        __put_back(bits)
        case (command = @commands.fetch(number, :default))
        when :default
          if number == 2 then Kernel.raise(Interrupt, "")
          elsif RAISING__.include?(number) then Kernel.raise(SignalException, "SIG#{signame(number)}")
          end
        when :exit then Kernel.exit
        when nil, true then nil
        else __run(command, number)
        end
        bits = __take
        number = 0
      end
    end

    def __run(command, number)
      $__trapping = true
      String === command ? eval(command, TOPLEVEL_BINDING) : command.call(number)
    ensure
      $__trapping = false
    end

    def __at_exit
      command = @commands.delete(0)
      __run(command, 0) unless command.nil? || command == true || command == :exit
    end
  end
end

module Kernel
  def trap(...) = Signal.trap(...)
  private :trap
end
