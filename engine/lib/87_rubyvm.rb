# RubyVM's parts that show what the compiler made of a program.
class << RubyVM::FrozenCore
  # The text of -e.
  attr_accessor :__script
end

module RubyVM::AbstractSyntaxTree
  class << self
    def parse(string, keep_script_lines: RubyVM.keep_script_lines, error_tolerant: false, keep_tokens: false)
      return Node.__tolerant(String.__given(string), "<parsed>", keep_script_lines, keep_tokens) if error_tolerant

      Node.__tree(String.__given(string), "<parsed>", keep_script_lines, tokens: keep_tokens)
    rescue SyntaxError => e
      # There is no file to name.
      raise SyntaxError, e.message.gsub(/^<parsed>:\d+: /, ""), cause: nil
    end

    def parse_file(pathname, keep_script_lines: RubyVM.keep_script_lines, error_tolerant: false, keep_tokens: false)
      path = File.path(pathname)
      return Node.__tolerant(File.binread(path).force_encoding(Encoding::UTF_8), path, keep_script_lines, keep_tokens) if error_tolerant

      Node.__tree(File.binread(path).force_encoding(Encoding::UTF_8), path, keep_script_lines, tokens: keep_tokens)
    end

    def of(body, keep_script_lines: RubyVM.keep_script_lines, error_tolerant: false, keep_tokens: false)
      place = __place(body) or return
      path, evaluated, at, shape, text = place
      raise ArgumentError, "cannot get AST for method defined in eval" if evaluated && path != "-e" && text.nil?

      text ||= path == "-e" ? RubyVM::FrozenCore.__script : File.binread(RubyVM::FrozenCore.__full_path(path))
      node, codes = Node.__tree_and_code(text.dup.force_encoding(Encoding::UTF_8), path, keep_script_lines, tokens: keep_tokens)
      id = __node_in(codes, shape, at) and Node.__node(node.instance_variable_get(:@__tree), id)
    end

    def node_id_for_backtrace_location(location)
      raise TypeError, "Thread::Backtrace::Location object expected" unless Thread::Backtrace::Location === location

      path, evaluated, at, shape = __place(location)
      return if path.nil? || evaluated && path != "-e"

      text = path == "-e" ? RubyVM::FrozenCore.__script : File.binread(RubyVM::FrozenCore.__full_path(path))
      __node_in(RubyVM::FrozenCore.__ast(text.dup.force_encoding(Encoding::UTF_8), path, 1, 2)[4], shape, at)
    end

    private

    def __place(body)
      case body
      when Thread::Backtrace::Location
        place = body.__place and RubyVM::FrozenCore.__code_at(place)
      when Proc, Method, UnboundMethod then RubyVM::FrozenCore.__code_of(body)
      else raise TypeError, "wrong argument type #{body.class} (expected Proc/Method/UnboundMethod)"
      end
    end

    # The node a step of some code came from, or the one all of it came from.
    def __node_in(codes, shape, at)
      code = Integer === shape ? codes[shape] : codes.find { |c| c[0, 5] == shape }
      return unless code

      return code[5][0] unless at

      steps = code[5]
      found = nil
      i = 1
      while i < steps.size && steps[i] < at
        found = steps[i + 1]
        i += 2
      end
      found
    end
  end

  class Node
    # The compiler's numbers for the kinds of nodes, from 1.
    TYPES__ = %i[SCOPE BLOCK IF UNLESS CASE CASE2 CASE3 WHEN IN WHILE UNTIL ITER FOR FOR_MASGN BREAK NEXT REDO RETRY BEGIN RESCUE
      RESBODY ENSURE AND OR MASGN LASGN DASGN GASGN IASGN CDECL CVASGN OP_ASGN1 OP_ASGN2 OP_ASGN_AND OP_ASGN_OR OP_CDECL CALL
      OPCALL FCALL VCALL QCALL SUPER ZSUPER LIST ZLIST HASH RETURN YIELD LVAR DVAR GVAR IVAR CONST CVAR NTH_REF BACK_REF MATCH
      MATCH2 MATCH3 LIT STR DSTR XSTR DXSTR EVSTR DREGX ONCE ARGS OPT_ARG KW_ARG POSTARG ARGSCAT ARGSPUSH SPLAT DEFN DEFS ALIAS
      VALIAS UNDEF CLASS MODULE SCLASS COLON2 COLON3 DOT2 DOT3 FLIP2 FLIP3 SELF NIL TRUE FALSE ERRINFO DEFINED POSTEXE DSYM
      ATTRASGN LAMBDA ARYPTN FNDPTN HSHPTN ERROR BLOCK_PASS].freeze
    # What the numbers in a node are, in the order `children` gives them: nodes unless said otherwise.
    SHAPES__ = {
      IF: "abc", UNLESS: "abc", CASE: "ab", CASE2: "ab", CASE3: "ab", WHEN: "abc", IN: "abc", ITER: "ab", FOR: "ab", FOR_MASGN: "a",
      BREAK: "a", NEXT: "a", RETURN: "a", REDO: "", RETRY: "", BEGIN: "a", RESCUE: "abc", RESBODY: "abc", ENSURE: "ab",
      SUPER: "a", ZSUPER: "", ZLIST: "", HASH: "a", YIELD: "a", MATCH3: "ab", ONCE: "a", EVSTR: "a", ARGSCAT: "ab", ARGSPUSH: "ab",
      SPLAT: "a", BLOCK_PASS: "ab", ALIAS: "ab", UNDEF: "a", CLASS: "acb", MODULE: "ab", SCLASS: "ab", DOT2: "ab", DOT3: "ab",
      FLIP2: "ab", FLIP3: "ab", SELF: "", NIL: "", TRUE: "", FALSE: "", ERRINFO: "", DEFINED: "a", POSTEXE: "c", LAMBDA: "a",
      OPT_ARG: "ab", KW_ARG: "ab", ERROR: "",
      LASGN: "Ab", DASGN: "Ab", IASGN: "Ab", CVASGN: "Ab", GASGN: "Ab", CALL: "aBc", OPCALL: "aBc", QCALL: "aBc", ATTRASGN: "aBc",
      FCALL: "Bc", VCALL: "B", LVAR: "A", DVAR: "A", IVAR: "A", CONST: "A", CVAR: "A", GVAR: "A", DEFN: "Ab", DEFS: "aBc",
      VALIAS: "AB", COLON2: "aB", COLON3: "B", OP_ASGN1: "aBcd", OP_CDECL: "aCb", OP_ASGN_AND: "ab", OP_ASGN_OR: "ab",
      ARYPTN: "abcd", FNDPTN: "abcd", HSHPTN: "abc",
    }.freeze
    NO_NAME__ = 2199023255552
    MARKS__ = { 2199023255552 => :NODE_SPECIAL_NO_NAME_REST, 2199023255553 => :NODE_SPECIAL_REQUIRED_KEYWORD, 2199023255554 => :"||",
                2199023255555 => :"&&" }.freeze

    class << self
      undef_method :new

      def __tree(text, path, keep, line = 1, tokens: false)
        __tree_and_code(text, path, keep, line, false, tokens: tokens)[0]
      end

      # With error_tolerant CRuby's lexer gives an `end` for each that is missing at the end of the text, placed where the last
      # word stops. A text that is wrong in another way is one ERROR, where CRuby may still make out some of it.
      def __tolerant(text, path, keep, tokens)
        __tree(text, path, keep, tokens: tokens)
      rescue SyntaxError
        cut = text.b.rstrip.force_encoding(text.encoding)
        lines = cut.lines
        # Without a newline after it that is where it starts.
        full = [[lines.size, 1].max, lines.empty? ? 0 : lines.last.bytesize]
        stop = text.end_with?("\n") || lines.empty? ? full : [full[0], full[1] - lines.last.b[/\w+\z|.\z/n].size]
        tree = nil
        (1..cut.scan(/\b(?:def|begin|if|unless|while|until|case|for|class|module|do)\b/).size).each do |count|
          root, rows, tables, params, _codes, _data, strs, vals = RubyVM::FrozenCore.__ast("#{cut}\n#{"end\n" * count}", path, 1, false)
          0.step(rows.size - 9, 9) do |at|
            empty = rows[at + 5, 2] == rows[at + 7, 2]
            rows[at + 5, 2] = full if (rows[at + 5, 2] <=> full) > 0
            rows[at + 7, 2] = empty ? full : stop if (rows[at + 7, 2] <=> full) > 0
          end
          break tree = [root, rows, tables, params, strs, vals]
        rescue SyntaxError
          next
        end
        # A SCOPE without variables whose body is the ERROR.
        tree ||= [1, [0] * 9 + [TYPES__.index(:SCOPE) + 1, 0, 0, 2, 0, 1, 0, *full] + [TYPES__.index(:ERROR) + 1, 0, 0, 0, 0, 1, 0, *full], [[]], [], [], []]
        __node([tree[1], tree[2], tree[3], keep ? text.lines : nil, tokens ? RubyVM::FrozenCore.__tokens(text, path, 1) : nil, tree[4], tree[5]], tree[0])
      end

      def __tree_and_code(text, path, keep, line = 1, code = true, tokens: false)
        root, rows, tables, params, codes, data, strs, vals = RubyVM::FrozenCore.__ast(text, path, line, code)
        lines = (data == 0 ? text : text.byteslice(0, data - 1) + text.byteslice(data - 1..).lines.first).lines if keep
        [__node([rows, tables, params, lines, tokens ? RubyVM::FrozenCore.__tokens(text, path, line) : nil, strs, vals], root), codes]
      end

      def __node(tree, at)
        node = __blank
        node.instance_variable_set(:@__tree, tree)
        node.instance_variable_set(:@__at, at)
        node
      end
    end

    def type = TYPES__[@__tree[0][@__at * 9] - 1]
    def first_lineno = @__tree[0][@__at * 9 + 5]
    def first_column = @__tree[0][@__at * 9 + 6]
    def last_lineno = @__tree[0][@__at * 9 + 7]
    def last_column = @__tree[0][@__at * 9 + 8]
    def node_id = @__at
    def script_lines = @__tree[3]
    def all_tokens = @__tree[4]

    def tokens
      from = [first_lineno, first_column]
      to = [last_lineno, last_column]
      all_tokens&.select { |token| (from <=> token.last[0, 2]) <= 0 && (to <=> token.last[2, 2]) >= 0 }
    end

    def inspect = "#<#{self.class}:#{type}@#{first_lineno}:#{first_column}-#{last_lineno}:#{last_column}>"

    def source
      return unless script_lines

      lines = script_lines[first_lineno - 1..last_lineno - 1]
      lines[-1] = lines[-1].byteslice(0...last_column)
      lines[0] = lines[0].byteslice(first_column..)
      lines.join
    end

    def children
      kind, a, b, c, d = @__tree[0][@__at * 9, 5]
      kind = TYPES__[kind - 1]
      if (shape = SHAPES__[kind])
        list = shape.each_char.map do |field|
          value = case field.ord | 32
                  when 97 then a
                  when 98 then b
                  when 99 then c
                  else d
                  end
          field < "a" ? __name(value) : __child(value)
        end
        list.insert(1, kind == :OP_ASGN_AND ? :"&&" : :"||") if kind == :OP_ASGN_AND || kind == :OP_ASGN_OR
        list[2] = :NODE_SPECIAL_NO_REST_KEYWORD if kind == :HSHPTN && c == NO_NAME__
        return list
      end
      case kind
      when :SCOPE then [@__tree[1][a].map { |id| __name(id) }, __child(b), __child(c)]
      when :BLOCK, :LIST
        list = []
        at = @__at
        until at == 0
          list << __child(@__tree[0][at * 9 + 1])
          at = @__tree[0][at * 9 + 2]
        end
        list << nil if kind == :LIST
        list
      when :WHILE, :UNTIL then [__child(a), __child(b), c == 1]
      when :AND, :OR
        list = [__child(a)]
        while @__tree[0][b * 9] == @__tree[0][@__at * 9]
          list << __child(@__tree[0][b * 9 + 1])
          b = @__tree[0][b * 9 + 2]
        end
        list << __child(b)
      when :MASGN then [__child(a), __child(b), __child(c)]
      when :CDECL then a == 0 ? [__child(c), __name(@__tree[0][c * 9 + 2]), __child(b)] : [__name(a), __child(b)]
      when :OP_ASGN2 then [__child(a), d.odd?, __name(c), __name(d >> 1), __child(b)]
      when :NTH_REF then [:"$#{a}"]
      when :BACK_REF then [:"$#{a.chr}"]
      when :MATCH2 then c == 0 ? [__child(a), __child(b)] : [__child(a), __child(b), __child(c)]
      when :LIT, :MATCH then [@__tree[6][a - 1]]
      when :STR, :XSTR then [__text(a)]
      when :DSTR, :DXSTR, :DREGX, :DSYM
        return [@__tree[6][a - 1], nil, nil] if kind == :DREGX && d == 1

        b == 0 ? [__text(a), nil, nil] : [__text(a), __child(@__tree[0][b * 9 + 1]), __child(@__tree[0][b * 9 + 2])]
      when :POSTARG then [__child(a), __child(b)]
      when :ARGS
        pre, pre_init, opts, first_post, posts, post_init, rest, keys, kwrest, block, comma, none = @__tree[2][a]
        [pre, __child(pre_init), __child(opts), __name(first_post), posts, __child(post_init),
         comma ? :NODE_SPECIAL_EXCESSIVE_COMMA : __name(rest), none ? false : __child(keys), none ? false : __child(kwrest), __name(block)]
      end
    end

    private

    def __child(at)
      return nil if at == 0

      MARKS__[at] || Node.__node(@__tree, at)
    end

    def __name(id)
      return MARKS__[id] if MARKS__.key?(id)
      return nil if id == 0 || id >= 1099511627776

      @__tree[5][id - 1].to_sym
    end
    def __text(id) = id == 0 ? nil : @__tree[5][id - 1].dup
  end
end

class RubyVM
  # What the environment asks for, no less than the least, in whole pages.
  DEFAULT_PARAMS = { thread_vm_stack_size: [1_048_576, 16_384], thread_machine_stack_size: [1_048_576, 131_072], fiber_vm_stack_size: [131_072, 16_384],
                     fiber_machine_stack_size: [524_288, 131_072] }.to_h do |name, (usual, least)|
    given = ENV["RUBY_#{name.name.upcase}"]
    [name, given ? ([given.to_i, least].max + 4095) / 4096 * 4096 : usual]
  end.freeze
  __room(DEFAULT_PARAMS[:thread_vm_stack_size], false) if ENV["RUBY_THREAD_VM_STACK_SIZE"]
  __room(DEFAULT_PARAMS[:fiber_vm_stack_size], true) if ENV["RUBY_FIBER_VM_STACK_SIZE"]
  OPTS = ["direct threaded code", "operands unification", "inline method cache"]
  INSTRUCTION_NAMES = %w[
    nop getlocal setlocal getblockparam setblockparam getblockparamproxy getspecial setspecial
    getinstancevariable setinstancevariable getclassvariable setclassvariable opt_getconstant_path getconstant setconstant getglobal
    setglobal putnil putself putobject putspecialobject putstring concatstrings anytostring
    toregexp intern newarray newarraykwsplat duparray duphash expandarray concatarray
    splatarray splatkw newhash newrange pop dup dupn swap
    opt_reverse topn setn adjuststack defined definedivar checkmatch checkkeyword
    checktype defineclass definemethod definesmethod send opt_send_without_block objtostring opt_str_freeze
    opt_nil_p opt_str_uminus opt_newarray_send invokesuper invokeblock leave throw jump
    branchif branchunless branchnil once opt_case_dispatch opt_plus opt_minus opt_mult
    opt_div opt_mod opt_eq opt_neq opt_lt opt_le opt_gt opt_ge
    opt_ltlt opt_and opt_or opt_aref opt_aset opt_aset_with opt_aref_with opt_length
    opt_size opt_empty_p opt_succ opt_not opt_regexpmatch2 invokebuiltin opt_invokebuiltin_delegate opt_invokebuiltin_delegate_leave
    getlocal_WC_0 getlocal_WC_1 setlocal_WC_0 setlocal_WC_1 putobject_INT2FIX_0_ putobject_INT2FIX_1_
  ].then { |names| names + names.map { |name| "trace_#{name}" } }.each(&:freeze).freeze

  # The engine has no compiler of its own to machine code, so these are as in a Ruby that has them turned off.
  module YJIT
    class << self
      def enabled? = false
      def enable(stats: false) = false
      def stats_enabled? = false
      def trace_exit_locations_enabled? = false
      def runtime_stats(context: false) = nil
      def stats_string = +""
      def exit_locations = nil
      def reset_stats! = nil
      def code_gc = nil
      def simulate_oom! = nil
      def disasm(iseq) = nil
      def insns_compiled(iseq) = nil

      def dump_exit_locations(filename)
        raise ArgumentError, "--yjit-trace-exits must be enabled to use dump_exit_locations."
      end
    end
  end

  module RJIT
    class << self
      def enabled? = false
      def enable = nil
    end
  end
end

class << RubyVM
  undef_method :new

  def stat(what = (none = true; nil))
    invalid, names, shapes = RubyVM::FrozenCore.__vm_stat
    all = { constant_cache_invalidations: invalid, constant_cache_misses: 0, global_cvar_state: names, next_shape_id: shapes, shape_cache_size: 0 }
    return all if none
    return all.fetch(what) { raise ArgumentError, "unknown key: #{what}" } if Symbol === what
    return what.update(all) if Hash === what

    raise TypeError, "non-hash or symbol given"
  end

  def keep_script_lines = @__keep_script_lines || false

  def keep_script_lines=(on)
    @__keep_script_lines = self.__keeps = on ? true : false
  end
end

class NameError
  # The variables there were where a name was not found: for did_you_mean.
  def local_variables = @__locals || []
end
