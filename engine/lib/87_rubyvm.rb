# RubyVM's parts that show what the compiler made of a program.
module RubyVM::AbstractSyntaxTree
  class << self
    def parse(string, keep_script_lines: RubyVM.keep_script_lines, error_tolerant: false, keep_tokens: false)
      Node.__tree(String.__given(string), "<parsed>", keep_script_lines)
    end

    def parse_file(pathname, keep_script_lines: RubyVM.keep_script_lines, error_tolerant: false, keep_tokens: false)
      path = File.path(pathname)
      Node.__tree(File.binread(path).force_encoding(Encoding::UTF_8), path, keep_script_lines)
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
      FLIP2: "ab", FLIP3: "ab", SELF: "", NIL: "", TRUE: "", FALSE: "", ERRINFO: "", DEFINED: "a", POSTEXE: "a", LAMBDA: "a",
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

      def __tree(text, path, keep, line = 1)
        root, *tree = RubyVM::FrozenCore.__ast(text, path, line)
        tree << (keep ? text.lines : nil)
        __node(tree, root)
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
    def all_tokens = nil
    def tokens = nil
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
      when :LIT, :MATCH then [RubyVM::FrozenCore.__ast_literal(a)]
      when :STR, :XSTR then [__text(a)]
      when :DSTR, :DXSTR, :DREGX, :DSYM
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

    def __name(id) = MARKS__[id] || RubyVM::FrozenCore.__ast_name(id)
    def __text(id) = id == 0 ? nil : RubyVM::FrozenCore.__ast_text(id)
  end
end

class << RubyVM
  def keep_script_lines = @__keep_script_lines || false

  def keep_script_lines=(on)
    @__keep_script_lines = on ? true : false
  end
end
