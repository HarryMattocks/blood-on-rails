# Code as an object. The engine runs instructions of its own that are close to CRuby's plain ones; what `to_a` and `disasm` show
# is what CRuby 3.3 makes of the same text, which the compiler works out when it is asked.
class RubyVM::InstructionSequence
  KINDS__ = %i[top method block class rescue ensure eval main plain].freeze
  CATCHES__ = %i[rescue ensure retry break redo next].freeze
  # By the compiler's numbers: the plain ones, and from 1000 those CRuby makes of them.
  NAMES__ = %i[nop getlocal setlocal getblockparam setblockparam getblockparamproxy getspecial setspecial getinstancevariable
    setinstancevariable getclassvariable setclassvariable getconstant setconstant getglobal setglobal putnil putself putobject
    putspecialobject putstring concatstrings anytostring toregexp intern newarray newarraykwsplat duparray duphash expandarray
    concatarray splatarray splatkw newhash newrange pop dup dupn swap opt_reverse topn setn adjuststack defined definedivar
    checkmatch checkkeyword checktype defineclass definemethod definesmethod send objtostring invokesuper invokeblock leave throw
    jump branchif branchunless branchnil once].freeze
  MORE__ = %i[getlocal_WC_0 getlocal_WC_1 setlocal_WC_0 setlocal_WC_1 putobject_INT2FIX_0_ putobject_INT2FIX_1_ opt_getconstant_path
    opt_case_dispatch opt_str_freeze opt_str_uminus opt_aref_with opt_aset_with opt_newarray_send opt_neq opt_send_without_block
    opt_length opt_size opt_empty_p opt_nil_p opt_succ opt_not opt_plus opt_minus opt_mult opt_div opt_mod opt_eq opt_regexpmatch2
    opt_lt opt_le opt_gt opt_ge opt_ltlt opt_aref opt_and opt_or opt_aset].freeze
  # What each operand is: l a local, n a number, v a value, y a name, o a place in the code, i code, c a call, s a cache,
  # h a table of a `case`, p a constant's path.
  SHAPES__ = {
    getlocal: "ln", setlocal: "ln", getblockparam: "ln", setblockparam: "ln", getblockparamproxy: "ln", getspecial: "nn",
    setspecial: "n", getinstancevariable: "ys", setinstancevariable: "ys", getclassvariable: "ys", setclassvariable: "ys",
    getconstant: "y", setconstant: "y", getglobal: "y", setglobal: "y", putobject: "v", putspecialobject: "n", putstring: "v",
    concatstrings: "n", toregexp: "nn", newarray: "n", newarraykwsplat: "n", duparray: "v", duphash: "v", expandarray: "nn",
    splatarray: "v", newhash: "n", newrange: "n", dupn: "n", opt_reverse: "n", topn: "n", setn: "n", adjuststack: "n",
    defined: "nvv", definedivar: "ysv", checkmatch: "n", checkkeyword: "nn", checktype: "n", defineclass: "yin", definemethod: "yi",
    definesmethod: "yi", send: "ci", objtostring: "c", invokesuper: "ci", invokeblock: "c", throw: "n", jump: "o", branchif: "o",
    branchunless: "o", branchnil: "o", once: "is", getlocal_WC_0: "l", getlocal_WC_1: "l", setlocal_WC_0: "l", setlocal_WC_1: "l",
    opt_getconstant_path: "p", opt_case_dispatch: "ho", opt_str_freeze: "vc", opt_str_uminus: "vc", opt_aref_with: "vc",
    opt_aset_with: "vc", opt_newarray_send: "ny", opt_neq: "cc"
  }.tap { |all| MORE__.drop(14).each { |name| all[name] = "c" } }.freeze
  EVENTS__ = [[1, :RUBY_EVENT_LINE], [2, :RUBY_EVENT_CLASS], [4, :RUBY_EVENT_END], [8, :RUBY_EVENT_CALL], [16, :RUBY_EVENT_RETURN],
              [256, :RUBY_EVENT_B_CALL], [512, :RUBY_EVENT_B_RETURN], [16384, :RUBY_EVENT_RESCUE]].freeze
  LETTERS__ = [[1, "Li"], [2, "Cl"], [4, "En"], [8, "Ca"], [16, "Re"], [32, "Cc"], [64, "Cr"], [256, "Bc"], [512, "Br"],
               [16384, "Rs"]].freeze
  FLAGS__ = %w[ARGS_SPLAT ARGS_BLOCKARG FCALL VCALL ARGS_SIMPLE KWARG KW_SPLAT TAILCALL SUPER ZSUPER OPT_SEND KW_SPLAT_MUT].freeze
  SHOWN__ = [0, 1, 2, 3, 4, 7, 8, 9, 5, 6, 11, 10].freeze
  TYPES__ = %w[T_NONE T_OBJECT T_CLASS T_MODULE T_FLOAT T_STRING T_REGEXP T_ARRAY T_HASH T_STRUCT T_BIGNUM T_FILE T_DATA T_MATCH
               T_COMPLEX T_RATIONAL 16 T_NIL T_TRUE T_FALSE T_SYMBOL T_FIXNUM].freeze
  DEFINED__ = [nil, "nil", "instance-variable", "local-variable", "global-variable", "class variable", "constant", "method", "yield",
               "super", "self", "true", "false", "assignment", "expression", "ref", "func", "constant-from"].freeze
  OPTIONS__ = { inline_const_cache: true, peephole_optimization: true, tailcall_optimization: false, specialized_instruction: true,
                operands_unification: true, instructions_unification: false, frozen_string_literal: false,
                debug_frozen_string_literal: false, coverage_enabled: true, debug_level: 0 }

  class << self
    def compile(*args, **options)
      count = args.size + (options.empty? ? 0 : 1)
      raise ArgumentError, "wrong number of arguments (given #{count}, expected 1#{count == 0 ? "+" : "..5"})" unless count.between?(1, 5)

      source, file, path, line, given = args
      given = options unless options.empty?
      file = "<compiled>" if file.nil?
      path = file if path.nil?
      line = 1 if line.nil?
      [path, file].each { |name| raise TypeError, "wrong argument type #{[nil, true, false].include?(name) ? name.inspect : name.class} (expected String)" unless String === name }
      options = __options(given)
      raise ArgumentError, "string contains null byte" if file.b.include?("\0")

      source = File === source ? source.read : String.__given(source)
      keep = path.nil? || !File.file?(path)
      made = __make(source, file, path, line, "<compiled>", options, keep)
      made.instance_variable_set(:@__src, source) if !keep && made.instance_variable_get(:@__borc)
      made
    end
    alias new compile
    alias compile_prism compile

    def compile_file(*args, **options)
      count = args.size + (options.empty? ? 0 : 1)
      raise ArgumentError, "wrong number of arguments (given #{count}, expected 1#{count == 0 ? "+" : "..2"})" unless count.between?(1, 2)

      file, given = args
      given = options unless options.empty?
      file = File.path(file)
      source = File.open(file, "rb", &:read).force_encoding(Encoding::UTF_8)
      __make(source, file, File.realpath(file), 1, "<main>", __options(given), false)
    end
    alias compile_file_prism compile_file

    def compile_option = OPTIONS__.merge(frozen_string_literal: RubyVM::FrozenCore.__frozen_literals)

    def compile_option=(options)
      now = __options(options)
      RubyVM::FrozenCore.__frozen_literals = now[:frozen_string_literal]
      RubyVM::FrozenCore.__trace_literals if now[:debug_frozen_string_literal]
      OPTIONS__.replace(now)
    end

    def of(body)
      return body if RubyVM::InstructionSequence === body

      obj = RubyVM::FrozenCore.__iseq_of(body) and __intern(obj)
    end

    def disasm(body) = of(body)&.disasm
    alias disassemble disasm

    def load_from_binary(binary)
      binary = String.__given(binary)
      # Reuse small repeated binaries in O(1) while keeping the InstructionSequence object alive (bounded cache).
      if binary.bytesize <= 4096 && binary.bytesize >= 20
        key = [binary.byteslice(0, 20), binary.bytesize]
        taken = (@__taken_in ||= {})
        cached = taken[key]
        if cached && cached[1] == binary
          return cached[0]
        else
          made = __intern(RubyVM::FrozenCore.__iseq_load(binary))
          code = made.__code
          if RubyVM::FrozenCore.__iseq_part(binary, false)
            made.instance_variable_set(:@__binary, binary)
            __loaded[RubyVM::FrozenCore.__iseq_home(code)[0]] = made
          end
          taken.clear if taken.size >= 256
          taken[key] = [made, binary.dup]
          return made
        end
      end
      made = __intern(RubyVM::FrozenCore.__iseq_load(binary))
      code = made.__code
      if RubyVM::FrozenCore.__iseq_part(binary, false)
        made.instance_variable_set(:@__binary, binary)
        __loaded[RubyVM::FrozenCore.__iseq_home(code)[0]] = made
      end
      made
    end

    def load_from_binary_extra_data(binary) = RubyVM::FrozenCore.__iseq_part(String.__given(binary), true)

    # Code from binaries, by its compile's number, to find the text of a method in it.
    def __loaded = @__loaded ||= ObjectSpace::WeakMap.new

    def __options(given)
      case given
      when nil then compile_option
      when false then OPTIONS__.to_h { |name, value| [name, value == 0 || Integer === value ? 0 : false] }
      when true then OPTIONS__.to_h { |name, value| [name, Integer === value ? 1 : true] }
      when Hash
        compile_option.to_h do |name, value|
          to = given[name]
          [name, name == :debug_level ? (to.nil? ? value : Integer.__int32(to)) : to == true || to == false ? to : value]
        end
      else raise TypeError, "Compile option must be Hash/true/false/nil"
      end
    end

    def __bits(options)
      names = %i[inline_const_cache peephole_optimization tailcall_optimization specialized_instruction operands_unification]
      names.each_with_index.sum { |name, i| options[name] ? 1 << i : 0 } | (options[:debug_frozen_string_literal] ? 32 : 0)
    end

    def __make(source, file, path, line, label, options, keep = true)
      obj = RubyVM::FrozenCore.__iseq_compile(source, file, path, line, label, __bits(options), options[:frozen_string_literal], keep)
      obj.instance_variable_get(:@__borc) ? obj : __intern(obj)
    end

    # Deduplicate an already-rooted InstructionSequence object by its @__code.
    def __intern(obj, parent = nil)
      code = obj.__code
      @__made ||= ObjectSpace::WeakMap.new
      @__made[code] ||= obj.tap { |made| made.instance_variable_set(:@__parent, parent) if parent }
    end

    # The object for some code, by its number: always the same one while it is around.
    def __at(code, parent = nil)
      @__made ||= ObjectSpace::WeakMap.new
      @__made[code] ||= __blank.tap do |made|
        made.instance_variable_set(:@__code, code)
        made.instance_variable_set(:@__parent, parent) if parent
      end
    end
  end

  def __code = @__code || __materialize

  def __materialize
    borc = @__borc
    loaded = RubyVM::FrozenCore.__iseq_load(borc)
    code = loaded.instance_variable_get(:@__code)
    @__code = code
    @__borc = nil
    if RubyVM::FrozenCore.__iseq_part(borc, false)
      @__binary = borc
      RubyVM::InstructionSequence.__loaded[RubyVM::FrozenCore.__iseq_home(code)[0]] = self
    end
    made = RubyVM::InstructionSequence.instance_variable_get(:@__made) || RubyVM::InstructionSequence.instance_variable_set(:@__made, ObjectSpace::WeakMap.new)
    made[code] = self
    code
  end

  def eval = RubyVM::FrozenCore.__iseq_eval(__code)
  def path = -__info[0]
  def label = -__info[2]
  def first_lineno = __info[3]

  def absolute_path
    path, real, _, _, _, given = __info
    return real if real.nil? || given
    return if path == "-e" || path == "-"

    @__real ||= begin
      full = RubyVM::FrozenCore.__full_path(real)
      File.exist?(full) ? File.realpath(full) : File.expand_path(full)
    end
  end

  def base_label = label.sub(/\A(?:(?:block(?: \(\d+ levels\))?|rescue|ensure) in )+/, "")
  def inspect = "<#{self.class}:#{label}@#{path}:#{first_lineno}>"
  def script_lines = @__parent ? @__parent.script_lines : @__lines ||= RubyVM::FrozenCore.__iseq_text(__code)&.lines&.freeze

  def each_child
    RubyVM::FrozenCore.__iseq_children(__code).each { |code| yield RubyVM::InstructionSequence.__at(code, self) }
    self
  end

  def trace_points
    row = __row
    first = row[1]
    __infos(row).flat_map do |_, line, events|
      [[2, :class, first], [8, :call, first], [256, :b_call, first], [1, :line, line], [4, :end, line], [16, :return, line],
       [512, :b_return, line], [16384, :rescue, line]].filter_map { |bit, name, at| [at, name] if events & bit != 0 }
    end
  end

  def to_binary(extra = nil)
    raise "should be top of iseq" unless %i[top main method].include?(KINDS__[__info[4]])

    extra = String.__given(extra) if extra
    file = __info[1]
    keep = file.nil? || !File.file?(file)
    return RubyVM::FrozenCore.__borc_extra(@__borc, extra) if @__borc && @__keep == keep

    RubyVM::FrozenCore.__iseq_dump(__code, __source || "", keep, extra)
  end

  def to_a
    rows, at = __rows
    __array(rows, at)
  end

  def disasm
    rows, at = __rows
    __listing(rows, at, "")
  end
  alias disassemble disasm

  private

  def __info = @__info ||= RubyVM::FrozenCore.__iseq_info(__code)
  def __binary = @__binary

  # Its text, and the file's when the build or a binary did not keep one.
  def __source
    return @__src if @__src
    if @__borc
      embedded = RubyVM::FrozenCore.__iseq_part(@__borc, false)
      return embedded if embedded
      file = absolute_path
      return File.binread(file).force_encoding(Encoding::UTF_8) if file && File.file?(file)
      return nil
    end

    home = RubyVM::FrozenCore.__iseq_home(__code)
    return home[2] if home && home[2]
    from = home && RubyVM::InstructionSequence.__loaded[home[0]]
    if from && (bin = from.__send__(:__binary))
      embedded = RubyVM::FrozenCore.__iseq_part(bin, false)
      return embedded if embedded
    end

    file = absolute_path
    text = path == "-e" ? RubyVM::FrozenCore.__script : (File.binread(file).force_encoding(Encoding::UTF_8) if file && File.file?(file))
    text if text && (!home || RubyVM::FrozenCore.__iseq_mark(text) == home[3])
  end

  # What CRuby makes of the whole text this is from, and which piece of that this is.
  def __rows
    source = __source or raise NotImplementedError, "engine: the text of #{path} is no longer what this code was made from"
    if @__borc
      rows = RubyVM::FrozenCore.__iseq_tell(nil, source, path, first_lineno, label, @__bits, @__frozen)
      return [rows, 0]
    end
    home = RubyVM::FrozenCore.__iseq_home(__code)
    options = RubyVM::InstructionSequence.compile_option
    rows = RubyVM::FrozenCore.__iseq_tell(home&.first, source, path, 1, "", RubyVM::InstructionSequence.__bits(options), nil)
    at = home ? __code - home[1] : __place(source)
    raise NotImplementedError, "engine: the text of #{path} is no longer what this code was made from" unless at && rows[at]

    [rows, at]
  end

  # Which piece of a file the build compiled this is: they are in another order there.
  def __place(source)
    shape = RubyVM::FrozenCore.__iseq_shape(__code)
    RubyVM::AbstractSyntaxTree::Node.__tree_and_code(source.dup, path, false)[1].index { |code| code[0, 5] == shape }
  end

  def __row
    rows, at = __rows
    rows[at]
  end

  # [position, line, events, node] of each instruction; CRuby notes those that differ from the one before.
  def __infos(row)
    last = nil
    row[8].each_slice(4).drop(1).select { |_, *what| (last != what).tap { last = what } }
  end

  def __operands(name, step)
    SHAPES__.fetch(name, "").each_char.zip(step.drop(1))
  end

  def __instruction(number) = number < 1000 ? NAMES__[number] : MORE__[number - 1000]

  def __array(rows, at)
    name, first, numbers, locals, opts, keys, code, catches, notes, node, place = rows[at]
    kind, stack, lead, rest, posts, post_at, required, kwbits, kwrest, block, flags = numbers
    labels = {}
    label = ->(to) { labels[to] ||= :"label_#{to}" }
    params = {}
    params[:opt] = opts.map(&label) unless opts.empty?
    params[:lead_num] = lead if lead > 0
    params.update(post_num: posts, post_start: post_at) if posts > 0
    params[:rest_start] = rest - 1 if rest > 0
    params[:block_start] = block - 1 if block > 0
    params.update(kwbits: kwbits - 1, keyword: keys.each_with_index.map { |key, i| i < required ? key[0] : key }) unless keys.empty?
    params[:kwrest] = kwrest - 1 if kwrest > 0
    params[:ambiguous_param0] = true if flags & 1 != 0

    slots = notes.each_slice(4).drop(1)
    steps = code.map do |step|
      name_ = __instruction(step[0])
      [name_, *__operands(name_, step).map do |kind_, value|
        case kind_
        when "o" then label[value]
        when "i" then value && __array(rows, value)
        when "h" then value.each_slice(2).flat_map { |key, to| [key, label[to]] }
        when "c"
          mid, flag, argc, names = value
          call = { mid: mid, flag: flag }
          call[:kw_arg] = names if flag & 32 != 0
          call[:orig_argc] = argc
          call
        else value
        end
      end]
    end
    caught = catches.map { |what, inner, from, to, cont, sp| [CATCHES__[what], inner && __array(rows, inner), label[from], label[to], label[cont], sp] }

    body = []
    last = line = nil
    slots.zip(steps) do |(pos, *what), step|
      body << labels[pos] if labels[pos]
      if last != what
        if what[0] > 0 && line != what[0]
          line = what[0]
          body << line
        end
        EVENTS__.each { |bit, event| body << event if what[1] & bit != 0 }
        last = what
      end
      body << step
    end
    size = lead + [opts.size - 1, 0].max + (rest > 0 ? 1 : 0) + posts + (keys.empty? ? 0 : keys.size + 1) + (kwrest > 0 ? 1 : 0) + (block > 0 ? 1 : 0)
    misc = { arg_size: size, local_size: locals.size, stack_max: stack, node_id: node, code_location: place, node_ids: slots.map { |note| note[3] } }
    ["YARVInstructionSequence/SimpleDataFormat", 3, 3, 1, misc, name, path, absolute_path, first, KINDS__[kind],
     locals.each_with_index.map { |local, i| local || locals.size - i + 1 }, params, caught, body]
  end

  def __local(rows, at, level, slot)
    level.times { at = __outer(rows, at) }
    names = at.is_a?(Array) ? at : rows[at][3]
    i = names.size - slot + 2
    __local_at(names, i)
  end

  def __local_at(names, i)
    name = names[i]
    shown = name.nil? ? "?" : name.to_s
    shown = shown.inspect if name && !shown.match?(/\A[[:lower:]_[^\0-\x7f]][[:alnum:]_[^\0-\x7f]]*\z/)
    "#{shown}@#{i}"
  end

  # The code around a piece of code: the one that mentions it.
  def __outer(rows, at)
    @__outers ||= rows.each_with_index.with_object({}) do |(row, i), out|
      row[7].each { |c| out[c[1]] = i if c[1] }
      row[6].each { |step| __operands(__instruction(step[0]), step).each { |kind, value| out[value] = i if kind == "i" && value } }
    end
    @__outers.fetch(at)
  end

  def __listing(rows, at, indent)
    name, _, numbers, locals, opts, keys, code, catches, notes, _, place = rows[at]
    _, _, lead, rest, posts, post_at, required, _, kwrest, block, = numbers
    out = +"#{indent}== disasm: #<ISeq:#{name}@#{path}:#{place[0]} (#{place[0]},#{place[1]})-(#{place[2]},#{place[3]})>\n"
    done = {}
    unless catches.empty?
      out << indent << "== catch table\n"
      deeper = "#{indent}| "
      catches.each do |kind, inner, from, to, cont, sp|
        out << indent << format("| catch type: %-6s st: %04d ed: %04d sp: %04d cont: %04d\n", CATCHES__[kind], from, to, [sp].pack("L").unpack1("l"), cont)
        next if inner.nil? || done[inner]

        out << __listing(rows, inner, deeper)
        done[inner] = true
      end
      out << indent << "|#{"-" * 72}\n"
    end
    unless locals.empty?
      out << indent << format("local table (size: %d, argc: %d [opts: %d, rest: %d, post: %d, block: %d, kw: %d@%d, kwrest: %d])\n",
                              locals.size, lead, [opts.size - 1, 0].max, rest - 1, posts, block - 1, keys.empty? ? -1 : keys.size,
                              keys.empty? ? -1 : required, kwrest - 1)
      locals.each_index do |i|
        what = +""
        what << "Arg" if i < lead
        what << "Opt=#{opts[i - lead]}" if !opts.empty? && i >= lead && i < lead + opts.size - 1
        what << "Rest" if rest == i + 1
        what << "Post" if posts > 0 && i >= post_at && i < post_at + posts
        what << "Kwrest" if kwrest == i + 1
        what << "Block" if block == i + 1
        shown = __local_at(locals, i)
        shown << "<#{what}>" unless what.empty?
        out << indent << format("[%2d] ", locals.size - i) << shown.ljust(11)
      end
      out.sub!(/ +\z/, "")
      out << "\n"
    end

    ivars, cvars, onces, = notes
    slots = notes.each_slice(4).drop(1)
    inside = []
    paths = -1
    before = 0
    code.each_with_index do |step, i|
      pos, line, events = slots[i]
      name_ = __instruction(step[0])
      operands = __operands(name_, step)
      width = operands.size + 1
      words = operands.each_with_index.map do |(kind, value), n|
        case kind
        when "l" then __local(rows, at, name_.end_with?("_WC_0") ? 0 : name_.end_with?("_WC_1") ? 1 : operands[1][1], value)
        when "n"
          if name_ == :defined && n == 0 then DEFINED__[value]
          elsif name_ == :checktype then TYPES__[value]
          else value.to_s
          end
        when "y" then value.inspect
        when "v"
          if name_ == :defined && n == 1 && Integer === value && value != 0 then value.odd? ? ":$#{(value >> 1).chr}" : ":$#{value >> 1}"
          else value.inspect
          end
        when "o" then value.to_s
        when "i"
          inside << value if value
          value ? rows[value][0] : "nil"
        when "s" then "<is:#{value + (name_ == :once ? ivars + cvars : name_.end_with?("classvariable") ? ivars : 0)}>"
        when "p"
          paths += 1
          "<ic:#{ivars + cvars + onces + paths} #{value.join("::")}>"
        when "h" then "<cdhash>"
        when "c" then __call(value)
        end
      end
      text = format("%04d %-38s %s", pos, name_, words.join(", "))
      if line != 0 && line != before
        text = "#{text}#{" " * (text.bytesize > 70 ? 0 : 70 - text.bytesize)}#{format("(%4d)", line)}"
      end
      before = line
      text << "[#{LETTERS__.filter_map { |bit, two| two if events & bit != 0 }.join}]" if events != 0
      out << indent << text.sub(/ +\z/, "") << "\n"
    end
    inside.each do |inner|
      next if done[inner]

      out << "\n" << __listing(rows, inner, indent)
    end
    out
  end

  def __call((mid, flag, argc, names))
    parts = []
    parts << "mid:#{mid}" if mid
    parts << "argc:#{argc + names.size}"
    parts << "kw:[#{names.join(",")}]" if flag & 32 != 0
    parts << SHOWN__.filter_map { |i| FLAGS__[i] if flag[i] == 1 }.join("|") if flag != 0
    "<calldata!#{parts.join(", ")}>"
  end
end
