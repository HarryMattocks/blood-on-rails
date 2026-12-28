# frozen_string_literal: true

require "digest"
require "rbconfig"

# Packs Ruby bytecode into one image for the engine. Everything is little-endian u32 unless noted.
#
#   "BORI" version
#   strings  count, then { length, encoding, bytes, padding to 4 }
#   values   count, then { tag, words }            literals, as trees of earlier values
#   calls    count, then { method, flags, argc, keyword count, keywords }
#   iseqs    count, then { word count, words }     see #iseq
#   scripts  count, then { key string, iseq }      a path, or "eval:<sha1>:<path>:<line>"
class Pack
  VERSION = 3
  OPTIONS = { specialized_instruction: false, operands_unification: false, inline_const_cache: false,
              instructions_unification: false, tailcall_optimization: false }.freeze
  # The engine's instruction numbers. Order is the contract: append only.
  OPS = %i[
    nop getlocal setlocal getblockparam setblockparam getblockparamproxy getspecial setspecial getinstancevariable
    setinstancevariable getclassvariable setclassvariable getconstant setconstant getglobal setglobal putnil putself
    putobject putspecialobject putstring concatstrings anytostring toregexp intern newarray newarraykwsplat duparray
    duphash expandarray concatarray splatarray splatkw newhash newrange pop dup dupn swap opt_reverse topn setn
    adjuststack defined definedivar checkmatch checkkeyword checktype defineclass definemethod definesmethod send
    objtostring invokesuper invokeblock leave throw jump branchif branchunless branchnil once
  ].each_with_index.to_h.freeze
  TYPES = %i[top method block class rescue ensure eval main plain].each_with_index.to_h.freeze
  CATCH = %i[rescue ensure retry break redo next].each_with_index.to_h.freeze
  STOP_START = 1 << 29
  STOP_LINE = 1 << 30
  STOP_RESCUE = 1 << 31
  # An encoding's place in this list is its number in the engine.
  ENCODINGS = Encoding.list.each_with_index.to_h.freeze
  # What each operand is: v literal, y symbol, n number, l label, i iseq, c call, x dropped (inline caches).
  OPERANDS = Hash.new { |_, op| raise "bor: no operand list for #{op}" }.update(
    getlocal: "nn", setlocal: "nn", getblockparam: "nn", setblockparam: "nn", getblockparamproxy: "nn",
    getspecial: "nn", setspecial: "n", getinstancevariable: "yx", setinstancevariable: "yx", getclassvariable: "yx",
    setclassvariable: "yx", getconstant: "y", setconstant: "y", getglobal: "y", setglobal: "y", putobject: "v",
    putspecialobject: "n", putstring: "v", concatstrings: "n", toregexp: "nn", newarray: "n", newarraykwsplat: "n",
    duparray: "v", duphash: "v", expandarray: "nn", splatarray: "v", newhash: "n", newrange: "n", dupn: "n",
    opt_reverse: "n", topn: "n", setn: "n", adjuststack: "n", defined: "nvv", definedivar: "yxv", checkmatch: "n",
    checkkeyword: "nn", checktype: "n", defineclass: "yin", definemethod: "yi", definesmethod: "yi", send: "ci",
    objtostring: "c", invokesuper: "ci", invokeblock: "c", throw: "n", jump: "l", branchif: "l", branchunless: "l",
    branchnil: "l", once: "ix"
  ).freeze

  def initialize
    @strings, @values, @calls, @iseqs, @scripts = Table.new, Table.new, Table.new, [], {}
  end

  attr_reader :iseqs, :scripts

  # The Ruby half of the core library, as one script.
  def core
    # A file that starts with `# calls: as written` is Ruby's own Ruby, whose calls are all the program's to answer.
    @as_written, line = [], 1
    source = Dir[File.join(__dir__, "lib/*.rb")].sort.map do |path|
      text = File.read(path)
      @as_written << (line..line + text.count("\n")) if text.start_with?("# calls: as written")
      line += text.count("\n") + 1
      text
    end.join("\n") << "\n" << load_path
    add(RubyVM::InstructionSequence.compile(source, "<engine>", "<engine>", 1, **OPTIONS), text: source)
    @as_written = nil
    self
  end

  # The methods and blocks that take `**nil`, by type and first line.
  def no_keywords(source, first)
    return unless source&.b&.include?("**nil")

    source.b.each_line.with_index([first, 1].max).filter_map { |line, n| [line.match?(/\bdef\b/) ? :method : :block, n] if line.match?(/[(|,]\s*\*\*nil\s*[)|,;]/) }
  end

  # The ruby command: the switches and what they do. The engine runs it as its own code.
  def command
    source = File.read(File.join(__dir__, "command.rb"))
    add(RubyVM::InstructionSequence.compile(source, "<engine>", "<command>", 1, **OPTIONS))
    self
  end

  # Record what +block+ compiles.
  def record
    old = RubyVM::InstructionSequence.compile_option
    RubyVM::InstructionSequence.compile_option = OPTIONS
    seen = []
    trace = TracePoint.new(:script_compiled) { |t| seen << [t.eval_script&.dup, t.instruction_sequence] }
    trace.enable { yield }
    seen.each { |source, iseq| add(iseq, source) }
    self
  ensure
    RubyVM::InstructionSequence.compile_option = old
  end

  # Add a file, under another path if +as+ is given.
  def compile(path, as: path, main: false)
    full = File.expand_path(as)
    @label = main ? "<main>" : "<top (required)>"
    add(RubyVM::InstructionSequence.compile(File.read(path), as, full, 1, **OPTIONS))
  ensure
    @label = nil
  end

  def add(iseq, source = nil, text: source)
    text ||= File.binread(iseq.absolute_path) if iseq.absolute_path && File.exist?(iseq.absolute_path)
    @no_keywords = no_keywords(text, iseq.first_lineno)
    @own = iseq.path == "<engine>"
    @evaluated = source || iseq.absolute_path.nil?
    key = source ? "eval:#{Digest::SHA1.hexdigest(source)}:#{iseq.path}:#{iseq.first_lineno}" : iseq.absolute_path || iseq.path
    @scripts[string(key)] ||= iseq(iseq.to_a)
  end

  def to_s
    out = "BORI".b << [VERSION, 0].pack("V2")
    put_varu(out, @strings.size)
    @strings.each do |bytes, enc|
      if enc <= 2
        put_varu(out, (bytes.bytesize << 2) | enc)
      else
        put_varu(out, (bytes.bytesize << 2) | 3)
        put_varu(out, enc)
      end
      out << bytes
    end
    put_varu(out, @values.size)
    @values.each { |words| put_value(out, words) }
    put_varu(out, @calls.size)
    @calls.each do |words|
      mid, flags, argc, nkeys = words[0], words[1], words[2], words[3]
      put_varu(out, mid)
      put_varu(out, flags)
      put_varu(out, (argc << 1) | (nkeys > 0 ? 1 : 0))
      if nkeys > 0
        put_varu(out, nkeys)
        nkeys.times { |k| put_varu(out, words[4 + k]) }
      end
    end
    put_varu(out, @iseqs.size)
    @iseqs.each do |words|
      buf = "".b
      put_iseq(buf, words)
      put_varu(out, buf.bytesize)
      out << buf
    end
    put_varu(out, @scripts.size)
    @scripts.each { |ks, si| put_varu(out, ks); put_varu(out, si) }
    out[8, 4] = [bor_checksum(out, 12, out.bytesize)].pack("V")
    out
  end

  private
    def put_varu(out, v)
      x = v & 0xffffffff
      while x >= 128
        out << ((x & 127) | 128)
        x >>= 7
      end
      out << x
    end

    def put_varu64(out, v)
      x = v & 0xffffffffffffffff
      while x >= 128
        out << ((x & 127) | 128)
        x >>= 7
      end
      out << x
    end

    def put_vari(out, v)
      v = [v].pack("l<").unpack1("l<")
      u = ((v << 1) ^ (v >> 31)) & 0xffffffff
      put_varu(out, u)
    end

    def put_vari64(out, v)
      u = ((v << 1) ^ (v >> 63)) & 0xffffffffffffffff
      put_varu64(out, u)
    end

    def bor_checksum(b, from, to)
      h = 14695981039346656037
      mask = 0xffffffffffffffff
      i = from
      while i + 8 <= to
        lo, hi = b.byteslice(i, 8).unpack("V2")
        h = ((h ^ lo ^ (hi << 32)) * 1099511628211) & mask
        h = (h ^ (h >> 29)) & mask
        i += 8
      end
      while i < to
        h = ((h ^ b.getbyte(i)) * 1099511628211) & mask
        i += 1
      end
      (h ^ (h >> 32)) & 0xffffffff
    end

    def put_value(out, w)
      tag = w[0]
      out << tag
      case tag
      when 0, 1, 2 then nil
      when 3
        v = [w[1], w[2]].pack("V2").unpack1("q<")
        put_vari64(out, v)
      when 5
        out << [w[1], w[2]].pack("V2")
      when 4, 6, 7, 14, 15
        put_varu(out, w[1])
      when 8, 12, 13
        put_varu(out, w[1]); put_varu(out, w[2])
      when 9
        n = w[1]; put_varu(out, n)
        n.times { |k| put_varu(out, w[2 + k]) }
      when 10
        n = w[1]; put_varu(out, n)
        (n * 2).times { |k| put_varu(out, w[2 + k]) }
      when 11
        put_varu(out, w[1]); put_varu(out, w[2]); out << w[3]
      end
    end

    OP_WIDTHS = OPS.each_with_object([]) { |(name, num), a| a[num] = (OPERANDS.key?(name) ? OPERANDS[name].delete("x").size : 0) }.freeze

    def put_iseq(out, w)
      kind, name, path, line, locals, stack, lead, nopts = w[0], w[1], w[2], w[3], w[4], w[5], w[6], w[7]
      i = 8 + nopts
      rest, posts, post_at, nkeys, required, kwbits = w[i], w[i + 1], w[i + 2], w[i + 3], w[i + 4], w[i + 5]
      keys_at = i + 6
      i = keys_at + nkeys * 2
      kwrest, block, flags, nnames = w[i], w[i + 1], w[i + 2], w[i + 3]
      names_at = i + 4
      i = names_at + nnames
      ncode = w[i]; code_at = i + 1; i = code_at + ncode
      ncatches = w[i]; catches_at = i + 1; i = catches_at + ncatches * 6
      nlines = w[i]; lines_at = i + 1; i = lines_at + nlines * 2
      nstops = w[i]; stops_at = i + 1

      lead_nib = lead < 15 ? lead : 15
      out << ((kind & 15) | (lead_nib << 4))
      put_varu(out, lead) if lead >= 15
      put_varu(out, name)
      put_varu(out, path)
      put_vari(out, line)
      put_varu(out, locals)
      put_varu(out, stack)

      hflags = 0
      hflags |= 1 if nopts > 0
      hflags |= 2 if rest != 0 || posts != 0 || post_at != 0
      hflags |= 4 if nkeys > 0
      hflags |= 8 if kwrest != 0 || block != 0
      hflags |= 16 if flags != 0
      hflags |= 32 if ncatches > 0
      hflags |= 64 if nlines > 0
      hflags |= 128 if nstops > 0
      out << hflags

      if nlines > 0
        put_varu(out, nlines)
        prev_pc = 0; prev_ln = [line].pack("l<").unpack1("l<")
        nlines.times do |k|
          lpc = w[lines_at + k * 2]
          lno = [w[lines_at + k * 2 + 1]].pack("l<").unpack1("l<")
          put_varu(out, lpc - prev_pc)
          put_vari(out, lno - prev_ln)
          prev_pc = lpc; prev_ln = lno
        end
      end

      if nopts > 0
        put_varu(out, nopts)
        nopts.times { |k| put_varu(out, w[8 + k]) }
      end
      if (hflags & 2) != 0
        put_varu(out, rest); put_varu(out, posts); put_varu(out, post_at)
      end
      if nkeys > 0
        put_varu(out, nkeys); put_varu(out, required); put_varu(out, kwbits)
        nkeys.times { |k| put_varu(out, w[keys_at + k * 2]); put_varu(out, w[keys_at + k * 2 + 1]) }
      end
      if (hflags & 8) != 0
        put_varu(out, kwrest); put_varu(out, block)
      end
      put_varu(out, flags) if flags != 0
      nnames.times { |k| put_varu(out, w[names_at + k]) }

      put_varu(out, ncode)
      pc = 0
      while pc < ncode
        op = w[code_at + pc]
        if op == 1 && w[code_at + pc + 2] == 0
          out << 64; put_varu(out, w[code_at + pc + 1]); pc += 3
        elsif op == 2 && w[code_at + pc + 2] == 0
          out << 65; put_varu(out, w[code_at + pc + 1]); pc += 3
        elsif op == 51 && w[code_at + pc + 2] == 0
          out << 66; put_varu(out, w[code_at + pc + 1]); pc += 3
        elsif op >= 57 && op <= 60
          out << op; put_vari(out, w[code_at + pc + 1] - pc); pc += 2
        else
          out << op
          nw = OP_WIDTHS[op]
          nw.times { |k| put_varu(out, w[code_at + pc + 1 + k]) }
          pc += 1 + nw
        end
      end

      if ncatches > 0
        put_varu(out, ncatches)
        ncatches.times do |k|
          ca = catches_at + k * 6
          out << w[ca]
          put_varu(out, w[ca + 1])
          from = w[ca + 2]; to = w[ca + 3]
          put_varu(out, from)
          put_varu(out, to >= from ? to - from : 0)
          put_varu(out, w[ca + 4])
          sp = w[ca + 5] & 0xffffffff
          put_varu(out, sp == 0xffffffff ? 0 : sp + 1)
        end
      end

      if nstops > 0
        put_varu(out, nstops)
        prev_pc = 0
        nstops.times do |k|
          st = w[stops_at + k]
          spc = st & 0x1fffffff
          sbits = (st >> 29) & 7
          put_varu(out, ((spc - prev_pc) << 3) | sbits)
          prev_pc = spc
        end
      end
    end
    # Where Ruby keeps its own library, as `ruby --disable-gems` has it in $LOAD_PATH.
    def load_path
      dirs = $LOAD_PATH.map(&:to_s).select { |dir| dir.start_with?(RbConfig::CONFIG["rubylibprefix"]) && !dir.include?("/gems/") }
      "RubyVM::FrozenCore.__begin(#{dirs}, #{RbConfig::CONFIG.values_at("rubylibdir", "rubyarchdir")})"
    end

    # Rows numbered in the order they first appear.
    class Table
      include Enumerable
      def initialize = @rows = {}
      def add(row) = @rows[row] ||= @rows.size
      def size = @rows.size
      def each(&) = @rows.each_key(&)
    end

    # The bytes of a name. The engine's private ones, `__x`, `@__x` and `X__`, are kept so that no program can write them:
    # Vm.intern does the same for names in the engine's code.
    def name(sym)
      text = sym.name
      if @own
        text = text.sub(/\A(@{0,2})__(?!(?:send|id|method|callee|dir)__\z)(?=.)/, "\\1\x01")
        text = "\x01#{text}" if text.match?(/\A[A-Z]\w*__\z/) || text == "FrozenCore"
      end
      string(text)
    end

    def string(s)
      enc = ENCODINGS.fetch(s.encoding)
      @strings.add([s.b.freeze, enc])
    end

    def value(v)
      @values.add(case v
      when nil then [0]
      when false then [1]
      when true then [2]
      when Integer then v.bit_length < 62 ? [3, *[v].pack("q<").unpack("V2")] : [4, string(v.to_s(16))]
      when Float then [5, *[v].pack("E").unpack("V2")]
      when String then [6, string(v)]
      when Symbol then [7, name(v)]
      when Regexp then [8, string(v.source), v.options]
      when Array then v.map { value(_1) }.then { [9, _1.size, *_1] }
      when Hash then v.flat_map { |k, x| [value(k), value(x)] }.then { [10, _1.size / 2, *_1] }
      when Range then [11, value(v.begin), value(v.end), v.exclude_end? ? 1 : 0]
      when Rational then [12, value(v.numerator), value(v.denominator)]
      when Complex then [13, value(v.real), value(v.imaginary)]
      when Module then [14, string(v.name)]
      when Encoding then [15, string(v.name.encode("US-ASCII"))]
      else raise "bor: a #{v.class} literal is not supported yet"
      end)
    end

    # What C never asks an object but finds out itself. In the engine's own code these calls mean the core library's
    # method whatever a program defined: `x.class` there is `x.__class`, which Vm.find_twin looks up.
    PLAIN = %i[class equal? is_a? kind_of? instance_of? frozen? nil? ! freeze singleton_class ===].to_h { [_1, :"__#{_1}"] }.freeze

    def call(ci)
      kw = ci[:kw_arg] || []
      mid = ci[:mid]
      mid = PLAIN.fetch(mid, mid) if @own && !@as_written&.any? { _1.cover?(@line) }
      @calls.add([mid ? name(mid) + 1 : 0, ci[:flag], ci[:orig_argc], kw.size, *kw.map { value(_1) }])
    end

    # type, name, path, first line, locals, stack, then parameters, local names, code, catch table and lines.
    def iseq(a)
      raise "bor: #{a[0]}" unless a[0] == "YARVInstructionSequence/SimpleDataFormat"
      misc, name, path, first, type, locals, params, catches, body = a[4], a[5], a[6], a[8], *a[9..13]
      name = name.sub("<compiled>", @label) if @label
      # `to_a` leaves out that `def x(**nil)` takes no keywords.
      params = params.merge(accepts_no_kwarg: true) if @no_keywords&.include?([type, first])
      at = @iseqs.size
      @iseqs << nil
      outer, @line = @line, first
      code, lines, labels, stops, stop = [], [], {}, [], nil
      pc = 0
      body.each do |i|
        case i
        when Array then pc += 1 + OPERANDS_OF[i[0]].delete("x").size
        when Symbol then labels[i] = pc if i.start_with?("label_")
        end
      end
      # `"text".freeze` is one object however often it runs.
      ops = body.grep(Array)
      ops.each_cons(2) do |x, y|
        next unless x[0] == :putstring && y[0] == :send && !y[2] && %i[freeze -@].include?(y[1][:mid]) && y[1][:orig_argc] == 0 && y[1][:flag] == 16
        x[0] = :putobject
      end
      body.each do |i|
        case i
        when Integer
          lines.push(code.size, i) unless lines.last == i
          @line = i
        # Where a line, the body of a rescue or, after the defaults, the body of it all starts, for TracePoint and Coverage.
        when :RUBY_EVENT_CALL, :RUBY_EVENT_B_CALL then stop = (stop || 0) | STOP_START if code.any?
        when :RUBY_EVENT_LINE then stop = (stop || 0) | STOP_LINE
        when :RUBY_EVENT_RESCUE then stop = (stop || 0) | STOP_RESCUE
        when Array
          op, *args = i
          stops << (code.size | stop) if stop && !@own
          stop = nil
          kinds = OPERANDS_OF[op]
          raise "bor: #{op} has #{args.size} operands, expected #{kinds.size}" unless args.size == kinds.size
          code << OPS.fetch(op) { raise "bor: unknown instruction #{op}" }
          args.each_with_index { |arg, n| (w = operand(kinds[n], arg, labels)) && code << w }
        end
      end
      table = catches.flat_map do |kind, body_iseq, from, to, cont, sp|
        [CATCH.fetch(kind), body_iseq ? iseq(body_iseq) + 1 : 0, labels.fetch(from), labels.fetch(to), labels.fetch(cont), sp]
      end
      @iseqs[at] = [TYPES.fetch(type), string(name), string(path || ""), first, misc[:local_size], misc[:stack_max],
        *parameters(params, labels, locals), locals.size, *locals.map { _1.is_a?(Symbol) ? string(_1.name) + 1 : 0 },
        code.size, *code, catches.size, *table, lines.size / 2, *lines,
        stops.size, *stops]
      @line = outer
      at
    end

    OPERANDS_OF = Hash.new { |h, op| h[op] = OPS.key?(op) && !OPERANDS.key?(op) ? "" : OPERANDS[op] }

    def operand(kind, arg, labels)
      case kind
      when "n" then Integer(arg) & 0xffffffff
      when "v" then value(arg)
      when "y" then name(arg)
      when "l" then labels.fetch(arg)
      when "i" then arg ? iseq(arg) + 1 : 0
      when "c" then call(arg)
      end
    end

    # Counts and slots, 0 for none and slot + 1 otherwise.
    # `to_a` leaves out that `def x(...)` passes keywords on.
    def parameters(p, labels, names)
      slot = ->(k) { p[k] ? p[k] + 1 : 0 }
      opts = (p[:opt] || []).map { labels.fetch(_1) }
      keys = p[:keyword] || []
      required = keys.take_while { !_1.is_a?(Array) }.size
      # An optional keyword is [name] when its default is worked out in the method, else [name, literal].
      named = keys.flat_map { |k| k.is_a?(Array) ? [value(k[0]), k.size > 1 ? value(k[1]) + 1 : 0] : [value(k), 0] }
      flags = (p[:ambiguous_param0] ? 1 : 0) | (p[:accepts_no_kwarg] ? 2 : 0) | (names.include?(:"...") ? 4 : 0) | (@evaluated ? 8 : 0)
      [p[:lead_num] || 0, opts.size, *opts, slot[:rest_start], p[:post_num] || 0, p[:post_start] || 0,
        keys.size, required, slot[:kwbits], *named, slot[:kwrest], slot[:block_start], flags]
    end
end

if $PROGRAM_NAME == __FILE__
  out, *files = ARGV
  abort "usage: ruby pack.rb OUT FILE... | OUT --command" if files.empty?
  exit File.binwrite(out, Pack.new.core.command.to_s).positive? if files == ["--command"]
  File.binwrite(out, files.each_with_object(Pack.new.core) { |f, p| p.compile(f, main: f == files[0]) }.to_s)
end
