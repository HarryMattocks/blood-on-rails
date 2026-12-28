# The ruby command's options and way of starting, after CRuby's ruby.c. An image with this in it (pack.rb --command) makes
# the engine a `ruby`: rb IMAGE NAME [switches] [--] [programfile] [arguments].
class RubyVM::FrozenCore::Command
  FEATURES__ = %w[gems error_highlight did_you_mean syntax_suggest rubyopt frozen_string_literal rjit yjit].freeze
  DUMPS__ = %w[version copyright usage help yydebug syntax parsetree parsetree_with_comment insns insns_without_opt].freeze
  # Which come after the program is compiled.
  LATE__ = %w[yydebug syntax parsetree parsetree_with_comment insns insns_without_opt].freeze

  def initialize(name)
    @name = name
    @features = { "gems" => true, "error_highlight" => true, "did_you_mean" => true, "syntax_suggest" => true, "rubyopt" => true }
    @warn = {}
    @dump = []
    @modules = []
    @sources = @external = @internal = nil
  end

  def start(args)
    left = guard { options(args, false) }
    if @dump.include?("usage") || @dump.include?("help")
      usage(@dump.include?("help"))
      return
    end
    guard { more(ENV["RUBYOPT"], true) } if @features["rubyopt"] && ENV["RUBYOPT"]
    warning("-K is specified; it is for 1.8 compatibility and may cause odd behavior") if @source && $VERBOSE
    if @features["yjit"] && @features["rjit"]
      warning("RJIT and YJIT cannot both be enabled at the same time. Exiting")
      raise SystemExit.new(1)
    end
    puts(@prism ? RUBY_DESCRIPTION.sub(" [", " +PRISM [") : RUBY_DESCRIPTION) if @dump.include?("version") || @dump.include?("version_v")
    return if @dump.include?("version")
    return puts(RUBY_COPYRIGHT) if @dump.include?("copyright")

    unless @code
      return if left.empty? && @verbose

      @script = left.shift
      @script = "-" if @script.nil? || @script.empty?
      @script = search(@script) if @search
    end
    guard { encodings }
    ARGV.replace(left.map(&:freeze))
    guard { flags }
    code, line, data, real = @code ? [@code, 1, nil, nil] : guard { read }
    prepare
    main = compile(code, line, real)
    defaults
    guard { flags }
    dumped = @dump & LATE__
    unless dumped.empty?
      show(dumped, main)
      return
    end
    loops if @loop
    Thread::Backtrace.__limit = @limit if @limit
    if main[1]
      file = data || File.open(real, "rb")
      file.set_encoding(main[2])
      file.seek(main[1] + (@skipped || 0)) unless file.equal?($stdin)
      Object.const_set(:DATA, file)
    end
    RubyVM::FrozenCore.__run_main(main[0])
  end

  private

  # An error before the program begins is said to be at the command itself.
  def guard
    yield
  rescue RuntimeError, SystemCallError, LoadError, NameError => e
    e.set_backtrace([@name])
    raise
  end

  def warning(text) = $VERBOSE.nil? ? nil : $stderr.write("#{@name}: warning: #{text}\n")

  # ---------- the switches ----------

  def options(args, from_env)
    level = @level
    args = args.dup
    while (arg = args[0]) && arg.start_with?("-") && arg.size > 1
      args.shift
      break if short(arg.b[1..], arg, args, from_env) == :end
    end
    @level = level || @level_seen
    args
  end

  def short(rest, arg, args, from_env)
    until rest.empty?
      letter = rest[0]
      after = rest[1..]
      raise "invalid switch in RUBYOPT: -#{letter}" if from_env && "apnycshlSeixCXF0".include?(letter)

      case letter
      when "a" then @split = true
      when "p" then @print = @loop = true
      when "n" then @loop = true
      when "d"
        $DEBUG = true
        $VERBOSE = true
      when "y" then @dump << "yydebug"
      when "v", "w"
        unless letter == "v" && @verbose
          if letter == "v"
            @dump << "version_v"
            @verbose = true
          end
          unless @level
            @level_seen = true
            $VERBOSE = true
          end
          @warn[:deprecated] = @warn[:performance_default] = true
        end
      when "W"
        after = level(after) or return
      when "c" then @dump << "syntax"
      when "s" then @sflag = true if @sflag.nil?
      when "h"
        @dump << "usage"
        return :end
      when "l"
        @line = true
        $\ = $/
      when "S" then @search = true
      when "e"
        text = after.empty? ? args.shift : text_of(arg, after)
        raise "no code specified for -e" if text.nil?

        @code = (@code || +"") << text << "\n"
        return
      when "r"
        name = after.empty? ? args.shift : text_of(arg, after)
        @modules << name if name
        return
      when "i"
        ARGF.inplace_mode = text_of(arg, after)
        return
      when "x"
        @skip = true
        change(text_of(arg, after)) unless after.empty?
        return
      when "C", "X"
        dir = after.empty? ? args.shift : text_of(arg, after)
        fatal("Can't chdir") if dir.nil? || dir.empty?
        change(dir)
        return
      when "F"
        $; = Regexp.new(text_of(arg, after)) unless after.empty?
        return
      when "E"
        text = after.empty? ? args.shift : text_of(arg, after)
        raise "missing argument for -E" if text.nil?

        both(text, "-E")
        return
      when "U" then internal("UTF-8")
      when "K" then after = kcode(after)
      when "I"
        dirs = after.empty? ? args.shift : text_of(arg, after)
        include_dirs(dirs) if dirs
        return
      when "0"
        after = separator(rest)
      when "-"
        return :end if after.empty? || after == "\r"

        return long(text_of(arg, after), args, from_env)
      when "\r"
        raise "invalid option -\r  (-h will show valid options)" unless after.empty?
      else raise "invalid option -#{letter}  (-h will show valid options)"
      end
      rest = after
    end
  end

  # The end of an argument as text, not as bytes.
  def text_of(arg, bytes) = arg.byteslice(arg.bytesize - bytes.bytesize, bytes.bytesize)

  def level(after)
    if after.start_with?(":")
      name = after[1..]
      on = !name.delete_prefix!("no-")
      if (found = %w[deprecated experimental performance].find { |c| prefix?(c, name) }) then @warn[found.to_sym] = on
      else warning("unknown warning category: `#{name}'")
      end
      return nil
    end
    number = after[/\A[0-7]/]
    value = number ? number.to_i : 2
    $VERBOSE = { 0 => nil, 1 => false }.fetch(value, true) unless @level
    @level_seen = true
    case value
    when 0 then @warn[:deprecated] = @warn[:experimental] = false
    when 1 then @warn[:deprecated] = false
    else @warn[:deprecated] = @warn[:experimental] = true
    end
    after[(number ? 1 : 0)..]
  end

  # A name may be cut short, and - and _ are the same in it.
  def prefix?(name, given) = !given.empty? && name.casecmp?(given.tr("-", "_")) || (given.size.positive? && name.downcase.start_with?(given.tr("-", "_").downcase))

  def separator(rest)
    digits = rest[/\A[0-7]{1,4}/]
    value = digits.to_i(8)
    $/ = value > 0o377 ? nil : value.zero? && digits.size >= 2 ? "" : value.chr
    rest[digits.size..]
  end

  def kcode(after)
    name = { "e" => "EUC-JP", "s" => "Windows-31J", "u" => "UTF-8", "n" => "ASCII-8BIT", "a" => "ASCII-8BIT" }[after[0]&.downcase]
    if name
      @source = name
      @external ||= name
    end
    after[1..] || ""
  end

  def change(dir)
    Dir.chdir(dir)
  rescue SystemCallError
    fatal("Can't chdir to #{dir}")
  end

  def fatal(text)
    $stderr.write("#{@name}: #{text} (fatal)\n")
    raise SystemExit.new(1)
  end

  def include_dirs(dirs)
    $LOAD_PATH.insert(@included ||= 0, *(new = dirs.split(":").reject(&:empty?).map { |dir| dir.start_with?("./") ? dir : File.expand_path(dir) }))
    @included += new.size
  end

  def external(name) = @external = once("default_external", @external, name)
  def internal(name) = @internal = once("default_internal", @internal, name)
  def once(type, old, name)
    raise "#{type} already set to #{old}" if old && !old.casecmp?(name)

    name
  end

  def both(text, option)
    first, second, extra = text.split(":", 3)
    external(first) if first && !first.empty?
    internal(second) if second && !second.empty?
    raise "extra argument for #{option}: #{extra}" if extra && !extra.empty?
  end

  ARGUMENTS__ = %w[enable disable encoding internal-encoding external-encoding parser dump backtrace-limit crash-report].freeze
  NOT_IN_ENV__ = %w[copyright version yydebug help dump].freeze

  def long(text, args, from_env)
    name = text[/\A(?:enable|disable|debug|rjit|yjit)(?=[-=]|\z)|\A[^=]*/]
    value = text[name.size + 1..] if text.size > name.size
    raise "invalid option --#{text}  (-h will show valid options)" if value.nil? && text.end_with?("-") || text == "debug-" || !known?(name, value)
    raise "invalid switch in RUBYOPT: --#{name}" if from_env && NOT_IN_ENV__.include?(name)

    if ARGUMENTS__.include?(name)
      value = args.shift if value.nil? && name != "dump"
      raise "missing argument for --#{name}" if value.nil? || value.empty?
    end
    case name
    when "copyright", "version", "yydebug" then @dump << name
    when "help"
      @dump << "help"
      return :end
    when "debug"
      if value.nil? || value.empty?
        $DEBUG = true
        $VERBOSE = true
      else value.split(",").each { |f| debug(f) }
      end
    when "enable", "disable" then value.split(",").each { |f| feature(f, name == "enable", name) }
    when "encoding" then both(value, "--encoding")
    when "internal-encoding" then internal(value)
    when "external-encoding" then external(value)
    when "parser"
      raise "unknown parser #{value}" unless %w[prism parse.y].include?(value)

      if value == "prism"
        @prism = true
        warning("The compiler based on the Prism parser is currently experimental and compatibility with the compiler based on " \
                "parse.y is not yet complete. Please report any issues you find on the `ruby/prism` issue tracker.")
      end
    when "verbose"
      @verbose = true
      $VERBOSE = true
    when "jit" then nil
    when "yjit"
      warning("Ruby was built without YJIT support. You may need to install rustc to build Ruby with YJIT.")
    when "rjit" then warning("RJIT support is disabled.")
    when "dump" then value.split(",").each { |d| dump(d) }
    when "backtrace-limit"
      raise "wrong limit for backtrace length" unless value.match?(/\A\s*[-+]?\d+\z/) && value.to_i.between?(-1, 2**63 - 1)

      @limit = value.to_i
    end
    nil
  end

  def known?(name, value)
    case name
    when "copyright", "version", "verbose", "jit", "yydebug", "help" then value.nil?
    when "debug", "rjit", "yjit" then true
    else ARGUMENTS__.include?(name)
    end
  end

  def feature(name, on, option)
    return FEATURES__.each { |f| @features[f] = on unless on && f == "rjit" } if prefix?("all", name)
    return if prefix?("jit", name)

    found = FEATURES__.select { |f| prefix?(f, name) }
    exact = found.find { |f| f == name.tr("-", "_").downcase }
    if exact || found.size == 1 then @features[exact || found[0]] = on
    elsif found.empty?
      warning("unknown argument for --#{option}: `#{name}'")
      warning("features are [#{FEATURES__.join(", ")}].")
    else raise "ambiguous feature: `#{name}' (#{found.join(", ")})"
    end
  end

  def debug(name)
    return RubyVM::FrozenCore.__trace_literals if prefix?("frozen_string_literal", name)

    warning("unknown argument for --debug: `#{name}'")
    warning("debug features are [frozen_string_literal].")
  end

  def dump(name)
    word = name[/\A[^+]*/]
    found = DUMPS__.find { |d| d == word.tr("-", "_") } || DUMPS__.find { |d| prefix?(d, word) }
    return @dump << found if found

    warning("don't know how to dump `#{name}',")
    warning("but only [#{DUMPS__.join(", ")}].")
  end

  # Switches from RUBYOPT or a script's first line. What the command line says about encodings stays.
  def more(text, from_env)
    words = text.split
    return if words.empty?

    words[0] = "-#{words[0]}" unless words[0].start_with?("-")
    source, external, internal, features, warn, limit = @source, @external, @internal, @features, @warn, @limit
    @source = @external = @internal = nil
    @features = {}
    @warn = {}
    front = @included
    until words.empty?
      words = options(words, from_env)
      break unless from_env

      words[0] = "-#{words[0]}" if words[0]
    end
    @included = front
    @source = source || @source
    @external = external || @external
    @internal = internal || @internal
    @features.merge!(features)
    @warn.merge!(warn)
    @limit = limit || @limit
  end

  # ---------- the program ----------

  TOO_LONG__ = "openpath: pathname too long (ignored)\n"
  def cut(text) = text.bytesize > 100 ? "#{text.byteslice(0, 100)}\"..." : "#{text}\""

  def search(name)
    if name.bytesize >= 4096
      warning("#{TOO_LONG__}\tFile \"#{cut(name)}\n") if $VERBOSE
      return name
    end
    return name if name.include?("/")

    [ENV["RUBYPATH"], ENV["PATH"]].compact.each do |list|
      list.split(":").each do |dir|
        # As dln_find.c has it, whose room for a path is PATH_MAX.
        dir = "#{ENV["HOME"]}#{dir[1..]}" if dir == "~" || dir.start_with?("~/")
        full = dir.empty? || dir.end_with?("/") ? dir + name : "#{dir}/#{name}"
        if full.bytesize > 4094
          warning(TOO_LONG__ + "\tDirectory \"#{cut(dir)}\n\tFile \"#{cut(name)}\n") if $VERBOSE
          next
        end
        return full if File.file?(full)
      end
    end
    name
  end

  # Said here, so the compiler need not.
  def cr_warning(line) = !$VERBOSE.nil? && line.end_with?("\r\n") ? $stderr.write("#{@name}: warning: shebang line ending with \\r may cause problems\n") : nil

  def read
    file = if @script == "-" then $stdin
           else
             begin
               raise Errno::EISDIR if File.directory?(@script)

               File.open(@script, "rb")
             rescue SystemCallError => e
               raise LoadError.new("#{e.class.new.message} -- #{@script}", path: @script), cause: nil
             end
           end
    if file.equal?($stdin)
      # What follows __END__ stays in the input for the program.
      text = +"".b
      while (line = file.gets("\n"))
        text << line.b
        break if line.b.match?(/\A__END__\r?\n?\z/) && !open?(text)
      end
      file.lineno = 0
      $. = 0
    else text = file.read
    end
    text = text.b
    first = 1
    if @skip || (text.start_with?("#!") && text.bytesize > 2 && !text[/\A.*/].include?("ruby"))
      cr_warning(text[/\A.*\n?/]) if text.start_with?("#!")
      at = 0
      first = 0
      lines = text.lines
      found = false
      lines.each do |line|
        first += 1
        break found = true if line.start_with?("#!") && line.index("ruby", 2)

        at += line.bytesize
      end
      raise LoadError, "no Ruby script found in input" unless found

      @skipped = at
      text = text.byteslice(at, text.bytesize)
    end
    if text.start_with?("#!")
      line = text[/\A.*\n?/]
      cr_warning(line)
      if (from = line.index(" -", line.index("ruby") || line.size))
        @level = nil
        more(line[from + 1..].chomp, false)
        encodings
      end
    end
    text.force_encoding(@source || (file.equal?($stdin) ? Encoding.find("locale") : Encoding::UTF_8))
    [text, first, file.equal?($stdin) ? file : nil, @script == "-" ? nil : File.realpath(@script)]
  end

  # Whether a text ends in the middle of a string, a heredoc or a comment, where __END__ is as good as any other line.
  def open?(text)
    RubyVM::InstructionSequence.compile(text.sub(/__END__\r?\n?\z/, ""))
    false
  rescue SyntaxError => e
    e.message.match?(/unterminated|can't find string|embedded document meets end of file/)
  end

  def encodings
    [@source, @external, @internal].compact.each do |name|
      found = Encoding.find(name) rescue raise("unknown encoding name - #{name}", cause: nil)
      raise "dummy encoding is not acceptable - #{name} " if found.dummy?
    end
    @code.force_encoding(@source || Encoding.find("locale")) if @code
    defaults
  end

  def defaults
    quiet, $VERBOSE = $VERBOSE, nil
    Encoding.default_external = @external || Encoding.find("locale")
    Encoding.default_internal = @internal
    $stdin.set_encoding(Encoding.default_external, Encoding.default_internal) if @external || @internal
    if @internal && Encoding.default_internal != Encoding.default_external
      [$stdout, $stderr].each { |io| io.set_encoding(Encoding.default_external, Encoding.default_internal) }
    end
    $VERBOSE = quiet
  end

  # What is ready before the program is read: warnings, the name, and the libraries asked for.
  def prepare
    if ENV["RUBY_FREE_AT_EXIT"] && Warning[:experimental] && !$VERBOSE.nil?
      warning("Free at exit is experimental and may be unstable")
    end
    @warn.each { |name, on| Warning[name] = on unless name == :performance_default }
    GC.__parameters if __env_gc
    RubyVM::FrozenCore.__frozen_literals = @features["frozen_string_literal"] if @features.key?("frozen_string_literal")
    # What only shows the program does not get ready to run it.
    showing = !(@dump & LATE__).empty?
    prelude if @features["gems"] && !showing
    @modules.clear if showing
    $0 = @code ? "-e" : @script
    RubyVM::FrozenCore.__script = @code
    Process.__argv0 = $0.dup.freeze
    main = TOPLEVEL_BINDING.receiver
    begin
      main.__send__(:require, @modules.shift) until @modules.empty?
    rescue Exception => e
      e.set_backtrace([*e.backtrace, "#{$0}:in `require'"])
      raise
    end
  end

  def prelude
    # gem_prelude.rb
    require "rubygems"
    library("error_highlight") if @features["error_highlight"]
    library("did_you_mean") if @features["did_you_mean"]
    library("syntax_suggest/core_ext") if @features["syntax_suggest"]
  end

  def library(name)
    require name
  rescue LoadError
    warn "`#{name.delete_suffix("/core_ext")}' was not loaded."
  end

  # -s: switches after the script's name become globals.
  def flags
    return unless @sflag

    @sflag = false
    while ARGV[0]&.start_with?("-")
      arg = ARGV.shift
      break if arg == "--"

      name, value = arg[1..].split("=", 2)
      raise NameError.new("invalid name for global variable - #{arg[/\A[^=]*/]}", arg) if name.match?(/[^-\w]/)

      RubyVM::FrozenCore.__set_global(:"$#{name.tr("-", "_")}", value || true)
    end
  end

  # Errors in -e are shown first, and then said to have been there.
  def compile(code, line, real)
    RubyVM::FrozenCore.__compile_main(code, @code ? "-e" : @script, line, modes, real)
  rescue SyntaxError => e
    unless @code
      e.set_backtrace([@script])
      raise
    end
    $stderr.puts(e.message)
    error = SyntaxError.new("compile error")
    error.set_backtrace([@name])
    raise error, cause: nil
  end

  def modes = (@split ? 1 : 0) | (@code ? 2 : 0) | (@line ? 4 : 0) | (@loop ? 8 : 0) | (@print ? 16 : 0)

  # With -n and -p these work on $_.
  def loops
    Kernel.module_eval do
      define_method(:sub) { |*args, &block| self.__last_line = __last_line.sub(*args, &block) }
      define_method(:gsub) { |*args, &block| self.__last_line = __last_line.gsub(*args, &block) }
      define_method(:chop) { self.__last_line = __last_line.chop }
      define_method(:chomp) { |*args| self.__last_line = __last_line.chomp(*args) }
      private :sub, :gsub, :chop, :chomp
      module_function :sub, :gsub, :chop, :chomp
    end
  end

  def show(what, main)
    puts "Syntax OK" if what.include?("syntax")
    left = what - %w[yydebug syntax]
    raise NotImplementedError, "--dump=#{left[0]} is not implemented" if left.any? { |d| !d.start_with?("insns") }

    puts RubyVM::InstructionSequence.__at(main[3]).disasm if left.any?
  end

  # ---------- help ----------

  # What comes after the name is the longer name, then the text. Lines after the first go below it.
  USAGE__ = [
    ["-0[octal]", "", "specify record separator (\\0, if no argument)\n(-00 for paragraph mode, -0777 for slurp mode)"],
    ["-a", "", "autosplit mode with -n or -p (splits $_ into $F)"],
    ["-c", "", "check syntax only"],
    ["-Cdirectory", "", "cd to directory before executing your script"],
    ["-d", ", --debug", "set debugging flags (set $DEBUG to true)"],
    ["-e 'command'", "", "one line of script. Several -e's allowed. Omit [programfile]"],
    ["-Eex[:in]", ", --encoding=ex[:in]", "specify the default external and internal character encodings"],
    ["-Fpattern", "", "split() pattern for autosplit (-a)"],
    ["-i[extension]", "", "edit ARGV files in place (make backup if extension supplied)"],
    ["-Idirectory", "", "specify $LOAD_PATH directory (may be used more than once)"],
    ["-l", "", "enable line ending processing"],
    ["-n", "", "assume 'while gets(); ... end' loop around your script"],
    ["-p", "", "assume loop like -n but print line also like sed"],
    ["-rlibrary", "", "require the library before executing your script"],
    ["-s", "", "enable some switch parsing for switches after script name"],
    ["-S", "", "look for the script using PATH environment variable"],
    ["-v", "", "print the version number, then turn on verbose mode"],
    ["-w", "", "turn warnings on for your script"],
    ["-W[level=2|:category]", "", "set warning level; 0=silence, 1=medium, 2=verbose"],
    ["-x[directory]", "", "strip off text before #!ruby line and perhaps cd to directory"],
    ["--jit", "", "enable JIT for the platform, same as --rjit (experimental)"],
    ["-h", "", "show this message, --help for more info"],
  ].freeze
  HELP__ = [
    ["--copyright", "", "print the copyright"],
    ["--dump={insns|parsetree|...}[,...]", "", "dump debug information. see below for available dump list"],
    ["--enable={jit|rubyopt|...}[,...]", ", --disable={jit|rubyopt|...}[,...]", "enable or disable features. see below for available features"],
    ["--external-encoding=encoding", ", --internal-encoding=encoding", "specify the default external or internal character encoding"],
    ["--parser={parse.y|prism}", ", --parser=prism", "the parser used to parse Ruby code (experimental)"],
    ["--backtrace-limit=num", "", "limit the maximum length of backtrace"],
    ["--verbose", "", "turn on verbose mode and disable script from stdin"],
    ["--version", "", "print the version number, then exit"],
    ["--crash-report=TEMPLATE", "", "template of crash report files"],
    ["-y", ", --yydebug", "print log of parser. Backward compatibility is not guaranteed"],
    ["--help", "", "show this message, -h for short message"],
  ].freeze
  LISTS__ = [
    ["Dump List", [
      ["insns", "", "instruction sequences"],
      ["insns_without_opt", "", "instruction sequences compiled with no optimization"],
      ["yydebug(+error-tolerant)", "", "yydebug of yacc parser generator"],
      ["parsetree(+error-tolerant)", "", "AST"],
      ["parsetree_with_comment(+error-tolerant)", "", "AST with comments"],
      ["prism_parsetree", "", "Prism AST with comments"],
    ]],
    ["Features", [
      ["gems", "", "rubygems (only for debugging, default: enabled)"],
      ["error_highlight", "", "error_highlight (default: enabled)"],
      ["did_you_mean", "", "did_you_mean (default: enabled)"],
      ["syntax_suggest", "", "syntax_suggest (default: enabled)"],
      ["rubyopt", "", "RUBYOPT environment variable (default: enabled)"],
      ["frozen-string-literal", "", "freeze all string literals (default: disabled)"],
    ]],
    ["Warning categories", [
      ["deprecated", "", "deprecated features"],
      ["experimental", "", "experimental features"],
      ["performance", "", "performance issues"],
    ]],
  ].freeze

  def usage(help)
    bright = $stdout.tty?
    columns = 0
    if help && bright
      pager = ENV["RUBY_PAGER"] || ENV["PAGER"]
      if pager && !pager.empty? && $stdin.tty?
        columns = ENV["COLUMNS"].to_i
        return IO.popen({ "LESS" => ENV["LESS"] || "-R +/^[A-Z].*" }, pager, "w") { |io| page(io, help, bright, columns) }
      end
    end
    page($stdout, help, bright, columns)
  end

  def page(io, help, bright, columns)
    heading = bright ? "\n\e[1;7m" : ""
    off = bright ? "\e[0m" : ""
    width = (columns > 80 ? (columns - 79) / 2 : 0) + 16
    io.print "#{heading.delete_prefix("\n")}Usage:#{off} #{@name} [switches] [--] [programfile] [arguments]\n"
    (help ? USAGE__[0..-2] : USAGE__).each { |row| help_line(io, row, help, bright, width, columns) }
    return unless help

    HELP__.each { |row| help_line(io, row, help, bright, width, columns) }
    LISTS__.each do |title, rows|
      io.print "#{heading}#{title}:#{off}\n"
      rows.each { |row| help_line(io, row, help, bright, width, columns) }
    end
  end

  def help_line(io, (name, second, text), help, bright, width, columns)
    on, off = bright ? ["\e[1m", "\e[0m"] : ["", ""]
    first, *rest = text.split("\n")
    if help && name.size + 1 > width && name.size + second.size + 2 >= columns
      io.print "  #{on}#{name}#{off}\n"
      io.print "  #{on}#{second.sub(/\A,? ?/, "")}#{off}\n" unless second.empty?
      io.print "#{" " * (width + 2)}#{first}\n"
    else
      wrap = help && name.size + second.size >= width
      io.print "  #{on}#{name}#{(help ? second : "").ljust(wrap ? 0 : (width - name.size).abs)}#{off}#{"\n  ".ljust(width + 3) if wrap}#{first}\n"
    end
    rest.each { |line| io.print "#{" " * (width + 2)}#{line}\n" } if help
  end
end
RubyVM::FrozenCore::Command.new($0).start(ARGV.dup)
