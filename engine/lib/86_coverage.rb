# The part of the coverage library that CRuby has in C; Ruby's own coverage.rb is on top. src/cover.blood counts.
RubyVM::FrozenCore.built_in["coverage.so"] = lambda do
  coverage = Module.__new do
    @__state = :idle
    @__mode = nil

    def self.supported?(mode)
      raise TypeError, "wrong argument type #{mode.nil? ? "nil" : mode.class} (expected Symbol)" unless Symbol === mode

      %i[lines oneshot_lines branches methods eval].include?(mode)
    end

    def self.__setup(given)
      raise "coverage measurement is already setup" if @__state != :idle

      bits = { lines: 1, branches: 2, methods: 4, eval: 16 }
      mode = 0
      if given.empty? then mode = 0
      elsif given[0] == :all then mode = 23
      else
        options = Hash.try_convert(given[0]) or raise TypeError, "no implicit conversion of #{[nil, true, false].include?(given[0]) ? given[0].inspect : given[0].class} into Hash"
        bits.each { |name, bit| mode |= bit if options[name] }
        if options[:oneshot_lines]
          raise "cannot enable lines and oneshot_lines simultaneously" if options[:lines]

          mode |= 9
        end
      end
      RubyVM::FrozenCore.__cover_setup(mode == 0 ? 1 : mode)
      @__mode = mode
      @__state = :suspended
      nil
    end

    def self.__resume
      raise "coverage measurement is not set up yet" if @__state == :idle
      raise "coverage measurement is already running" if @__state == :running

      RubyVM::FrozenCore.__cover_run(true)
      @__state = :running
      nil
    end

    def self.__suspend
      raise "coverage measurement is not running" if @__state != :running

      RubyVM::FrozenCore.__cover_run(false)
      @__state = :suspended
      nil
    end

    def self.__peek
      raise "coverage measurement is not enabled" if @__state == :idle

      mode = @__mode
      RubyVM::FrozenCore.__cover_peek.to_h do |path, lines, forks, methods|
        lines.freeze
        next [path, lines] if mode == 0

        file = {}
        file[mode & 8 != 0 ? :oneshot_lines : :lines] = lines if mode & 1 != 0
        if mode & 2 != 0
          id = -1
          file[:branches] = forks.to_h do |kind, place, arms|
            [[kind, id += 1, *place], arms.to_h { |name, at, count| [[name, id += 1, *at], count] }]
          end
        end
        if mode & 4 != 0
          calls = file[:methods] = {}
          methods.each do |owner, name, place, count|
            next if place[0] <= 0

            key = [owner, name, *place]
            calls[key] = (calls[key] || 0) + count
          end
        end
        [path, file]
      end.freeze
    end

    def self.__result(given)
      raise "coverage measurement is not enabled" if @__state == :idle

      stop = clear = true
      unless given.empty?
        options = Hash.try_convert(given[0]) or raise TypeError, "no implicit conversion of #{[nil, true, false].include?(given[0]) ? given[0].inspect : given[0].class} into Hash"
        stop = options[:stop]
        clear = options[:clear]
      end
      result = __peek
      if stop && !clear
        Kernel.warn("stop implies clear", uplevel: 1) unless $VERBOSE.nil?
        clear = true
      end
      RubyVM::FrozenCore.__cover_clear if clear
      if stop
        __suspend if @__state == :running
        RubyVM::FrozenCore.__cover_reset
        @__state = :idle
      end
      result
    end

    def self.__state = @__state
    core = self

    define_method(:setup) { |*given| core.__given_only(given); core.__setup(given) }
    define_method(:start) { |*given| core.__given_only(given); core.__setup(given); core.__resume }
    define_method(:resume) { core.__resume }
    define_method(:suspend) { core.__suspend }
    define_method(:result) { |*given| core.__given_only(given); core.__result(given) }
    define_method(:peek_result) { core.__peek }
    define_method(:state) { core.__state }
    define_method(:running?) { core.__state == :running }
    module_function :setup, :start, :resume, :suspend, :result, :peek_result, :state, :running?

    def self.__given_only(given)
      raise ArgumentError, "wrong number of arguments (given #{given.size}, expected 0..1)" if given.size > 1
    end
  end
  Object.const_set(:Coverage, coverage)
end
