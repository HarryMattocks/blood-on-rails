# frozen_string_literal: true

# Extracts self-contained Ruby snippets from ruby/spec/language and CRuby's test_syntax/test_parse
# and applies random mutations (operator/literal swaps, block wrapping, cache-warming loops,
# binding/eval local migration, GC.start, and mid-loop cache invalidation).
class SeedPool
  FORBIDDEN = /\b(fork|exec|system|spawn|sleep|exit|exit!|abort|at_exit|trap|kill|popen|open|unlink|delete|rmdir|mkdir|chmod|chown|File\.|Dir\.|IO\.|Socket|TCPSocket|Process\.|ENV\[|ObjectSpace\.|require_relative|require\s|load\s|__FILE__|__dir__|spec_helper|fixture|MSpec|ruby_exe|scratch_file|Tempfile|assert_separately|assert_in_out_err|should_receive|mock|stub|GC\.disable|Warning|TracePoint|Signal|Object\.|Kernel\.|BasicObject|top_level|TOPLEVEL_BINDING|DATA|__END__|[A-Z][A-Za-z0-9_]*Specs)\b|\b(?:BEGIN|END)\s*\{|^\s*(?:class|module)\s+(?:::)?(?:Object|BasicObject|Kernel|Module|Class|String|Array|Hash|Integer|Float|Numeric|Symbol|Proc|Method|NilClass|TrueClass|FalseClass|Range|Regexp|Exception|StandardError|Fiber|Thread|Enumerator)\b/

  def initialize(paths = nil)
    @snippets = []
    paths ||= default_paths
    paths.each { |p| harvest_file(p) if File.file?(p) }
    @snippets.uniq!
  end

  attr_reader :snippets

  def default_paths
    home = ENV["HOME"] || "/home/harry"
    list = []
    list.concat(Dir["#{home}/.local/share/bor/ref/ruby-spec/language/*_spec.rb"].sort)
    %w[
      test_syntax.rb test_parse.rb test_eval.rb test_proc.rb test_method.rb
      test_super.rb test_assignment.rb test_case.rb test_pattern_matching.rb
      test_whileuntil.rb test_refinement.rb test_exception.rb test_fiber.rb
      test_enumerator.rb test_beginendblock.rb
    ].each do |f|
      list << "#{home}/.local/share/bor/ref/tar/ruby-3.3.14/test/ruby/#{f}"
    end
    list
  end

  def harvest_file(path)
    text = File.read(path, encoding: "utf-8", invalid: :replace, undef: :replace)
    # 1. Extract string-quoted code from assert_valid_syntax / assert_equal(..., eval("...")) / eval("...")
    text.scan(/(?:eval|assert_valid_syntax|assert_normal_exit)\(\s*["']([^"'\n]{6,160})["']/).each do |m|
      s = m[0].gsub('\\n', "\n").gsub('\\"', '"').gsub("\\'", "'")
      add_candidate(s)
    end
    # 1b. Extract heredoc Ruby snippets (<<~'end;', <<-'end;', <<-RUBY, <<~RUBY, <<-'RUBY')
    text.scan(/<<[~-]['"]?(end;|RUBY)['"]?[^\n]*\n(.*?)^\s*\1\s*$/m).each do |m|
      body = m[1]
      next if body.bytesize > 900 || body.include?("assert_") || body.include?("EnvUtil") || body.include?("\#{")
      add_candidate(body)
    end
    # 2. Extract simple `it "..." do ... end` bodies from ruby/spec/language (replace `.should ==` with `p [...]`)
    text.scan(/^\s+it\s+["'][^"']+["']\s+do\n(.*?)^\s+end\n/m).each do |m|
      body = m[0]
      next if body.bytesize > 900 || body.include?("should_not") || body.include?("raise_error")
      next if body.match?(FORBIDDEN)
      next if body.match?(/\b(LanguageSpecs|Fixtures|ScratchPad)\b/)
      # Convert simple `lhs.should == rhs` into `p [lhs, rhs]`
      conv = body.gsub(/([^\n]+?)\.should\s*==\s*([^\n]+)/) { "p [(#{$1.strip}), (#{$2.strip})]" }
      next if conv.include?(".should")
      add_candidate(conv)
    end
  end

  def add_candidate(src)
    return if src.match?(FORBIDDEN)
    return if src.bytesize < 4 || src.bytesize > 1200
    return if src.match?(/\bwhile\s+true\b|\bloop\s+do\b|\bloop\s*\{/)
    # Must parse cleanly on the host Ruby
    RubyVM::InstructionSequence.compile(src, "(seed)", nil, 1)
    @snippets << src
  rescue SyntaxError, StandardError
    nil
  end

  def mutate(seed_num)
    return [nil, nil] if @snippets.empty?

    rng = Random.new(seed_num)
    base = @snippets[rng.rand(@snippets.size)].dup

    # Random operator / literal swap (skip on loops/redo/retry to preserve termination)
    unless base.match?(/\b(while|until|redo|retry|loop)\b/)
      case rng.rand(5)
      when 0
        base = base.sub(" + ", " - ") if base.include?(" + ")
      when 1
        base = base.sub(" == ", " != ") if base.include?(" == ")
      when 2
        base = base.sub(" < ", " <= ") if base.include?(" < ")
      when 3
        base = base.sub(/\b([1-9])\b/) { ($1.to_i + 1).to_s }
      end
    end

    # Wrap in cache-warming loop / block / closure / ensure / fiber / recursion / thread / tracepoint
    out = []
    wrap = rng.rand(9)
    case wrap
    when 0 # Warm caches across 4 iterations in a method + capture result
      out << "def __seed_run"
      out << base.lines.map { |l| "  #{l}" }.join
      out << "end"
      out << "res = []"
      out << "4.times { |i| res << (begin; __seed_run; rescue StandardError => e; [e.class.name, e.message]; end); GC.start if i == 2 }"
      out << "p res"
    when 1 # Inside a block reading/writing outer local + binding
      out << "outer = 1; res = []"
      out << "3.times do |i|"
      out << "  outer += i"
      out << "  bnd = binding if i == 1"
      out << "  eval('outer += 10', bnd) if i == 1"
      out << "  v = begin"
      out << base.lines.map { |l| "    #{l}" }.join
      out << "  rescue StandardError => e"
      out << "    [e.class.name, e.message]"
      out << "  end"
      out << "  res << [outer, v]"
      out << "end"
      out << "p res"
    when 2 # Inside Fiber
      out << "res = []"
      out << "f = Fiber.new do"
      out << "  3.times do |i|"
      out << "    v = begin"
      out << base.lines.map { |l| "      #{l}" }.join
      out << "    rescue StandardError => e"
      out << "      [e.class.name, e.message]"
      out << "    end"
      out << "    Fiber.yield([i, v])"
      out << "  end"
      out << "  :done"
      out << "end"
      out << "4.times { res << f.resume }"
      out << "p res"
    when 3 # Inside begin/ensure + proc call
      out << "pr = -> do"
      out << "  begin"
      out << base.lines.map { |l| "    #{l}" }.join
      out << "  rescue StandardError => e"
      out << "    [e.class.name, e.message]"
      out << "  ensure"
      out << "    @ens = (@ens || 0) + 1"
      out << "  end"
      out << "end"
      out << "p [pr.call, pr.call, pr.call, @ens]"
    when 4 # Cache warm then redefine helper method mid-loop
      out << "c = Class.new do"
      out << "  def run"
      out << base.lines.map { |l| "    #{l}" }.join
      out << "  end"
      out << "end"
      out << "o = c.new; res = []"
      out << "5.times do |i|"
      out << "  res << (begin; o.run; rescue StandardError => e; [e.class.name, e.message]; end)"
      out << "  def o.run; :overridden; end if i == 2"
      out << "end"
      out << "p res"
    when 5 # Recursive lean frames around seed
      out << "def __seed_rec(n)"
      out << "  return __seed_rec(n - 1) if n > 0"
      out << "  begin"
      out << base.lines.map { |l| "    #{l}" }.join
      out << "  rescue StandardError => e"
      out << "    [e.class.name, e.message]"
      out << "  end"
      out << "end"
      out << "p [__seed_rec(5), __seed_rec(5)]"
    when 6 # Inside a Thread
      out << "t = Thread.new do"
      out << "  begin"
      out << base.lines.map { |l| "    #{l}" }.join
      out << "  rescue StandardError => e"
      out << "    [e.class.name, e.message]"
      out << "  end"
      out << "end"
      out << "p t.value"
    when 7 # Cache warm + TracePoint toggle mid-loop
      out << "def __seed_tp"
      out << base.lines.map { |l| "  #{l}" }.join
      out << "end"
      out << "tp = TracePoint.new(:call) { |_| }"
      out << "res = []"
      out << "4.times do |i|"
      out << "  fn = -> { begin; __seed_tp; rescue StandardError => e; [e.class.name, e.message]; end }"
      out << "  res << (i == 2 ? tp.enable(&fn) : fn.call)"
      out << "end"
      out << "p res"
    else # Direct with rescue
      out << "p(begin"
      out << base.lines.map { |l| "  #{l}" }.join
      out << "rescue StandardError => e"
      out << "  [e.class.name, e.message]"
      out << "end)"
    end

    code = out.join("\n")
    # Ensure mutated code is syntactically valid (if e.g. `base` had `return` inside top-level)
    begin
      RubyVM::InstructionSequence.compile(code, "(mut)", nil, 1)
    rescue SyntaxError
      code = "def __seed_wrap\n#{base}\nend\np(begin; [__seed_wrap, __seed_wrap]; rescue StandardError => e; [e.class.name, e.message]; end)\n"
      begin
        RubyVM::InstructionSequence.compile(code, "(mut)", nil, 1)
      rescue SyntaxError
        return [nil, nil]
      end
    end
    [:seed_mut, code]
  end
end

if $PROGRAM_NAME == __FILE__
  pool = SeedPool.new
  puts "Harvested #{pool.snippets.size} self-contained snippets"
  3.times do |i|
    k, c = pool.mutate(100 + i)
    puts "=== sample #{i} (#{k}) ==="
    puts c
  end
end
