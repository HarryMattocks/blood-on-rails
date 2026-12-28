# The tokens of a text for RubyVM::AbstractSyntaxTree's keep_tokens. Ripper's lexer, which is CRuby's, finds them, and what CRuby
# calls each follows from the lexer's state before it.
class << RubyVM::FrozenCore
  # A list of [number, name, text, [first line, first column, last line, last column]].
  def __tokens(text, path, line)
    @tokenizer ||= __make_tokenizer
    lexer = @tokenizer.new(text, path, line)
    lexer.parse
    lexer.__tokens
  end

  def __make_tokenizer
    require "ripper"
    Class.new(Ripper) do
      include RubyVM::FrozenCore::Tokenizer

      Ripper::SCANNER_EVENTS.each do |event|
        define_method(:"on_#{event}") { |text| __token(event, text) } unless event.start_with?("_")
      end
    end
  end
end

module RubyVM::FrozenCore::Tokenizer
  # The states of the lexer, as in parse.y.
  EXPR_BEG = 1
  EXPR_END = 2
  EXPR_ENDARG = 4
  EXPR_ENDFN = 8
  EXPR_ARG = 16
  EXPR_FNAME = 128
  EXPR_DOT = 256
  EXPR_CLASS = 512
  EXPR_LABEL = 1024
  EXPR_LABELED = 2048
  EXPR_BEG_ANY = 1 | 64 | 512
  EXPR_ARG_ANY = 16 | 32
  NAMES = {
  sp: "tSP", nl: "nl", ignored_nl: "tIGNORED_NL", comment: "tCOMMENT", embdoc_beg: "tEMBDOC_BEG", embdoc: "tEMBDOC",
  embdoc_end: "tEMBDOC_END", comma: ",", semicolon: ";", period: ".", rparen: ")", rbracket: "]", rbrace: "}", const: "tCONSTANT",
  gvar: "tGVAR", ivar: "tIVAR", cvar: "tCVAR", label: "tLABEL", label_end: "tLABEL_END", int: "tINTEGER", float: "tFLOAT",
  rational: "tRATIONAL", imaginary: "tIMAGINARY", CHAR: "tCHAR", tlambda: "tLAMBDA", tlambeg: "tLAMBEG", symbeg: "tSYMBEG",
  tstring_beg: "tSTRING_BEG", tstring_content: "tSTRING_CONTENT", tstring_end: "tSTRING_END", regexp_beg: "tREGEXP_BEG",
  regexp_end: "tREGEXP_END", words_beg: "tWORDS_BEG", qwords_beg: "tQWORDS_BEG", symbols_beg: "tSYMBOLS_BEG",
  qsymbols_beg: "tQSYMBOLS_BEG", words_sep: "words_sep", embexpr_beg: "tSTRING_DBEG", embexpr_end: "tSTRING_DEND",
  embvar: "tSTRING_DVAR", heredoc_beg: "tHEREDOC_BEG", heredoc_end: "tHEREDOC_END"
  }.transform_values(&:to_sym).freeze
  OPERATORS = {
  "**" => "tPOW", "<=>" => "tCMP", "==" => "tEQ", "===" => "tEQQ", "!=" => "tNEQ", ">=" => "tGEQ", "<=" => "tLEQ", "&&" => "tANDOP",
  "||" => "tOROP", "=~" => "tMATCH", "!~" => "tNMATCH", ".." => "tDOT2", "..." => "tDOT3", "[]" => "tAREF", "[]=" => "tASET",
  "<<" => "tLSHFT", ">>" => "tRSHFT", "&." => "tANDDOT", "::" => "tCOLON2", "=>" => "tASSOC", "+@" => "tUPLUS", "-@" => "tUMINUS",
  "!@" => "!", "~@" => "~"
  }.transform_values(&:to_sym).freeze
  BEFORE_VALUE = { "+" => "tUPLUS", "-" => "tUMINUS", "*" => "tSTAR", "**" => "tDSTAR", "&" => "tAMPER" }.transform_values(&:to_sym).freeze

  def initialize(text, path, line)
    super
    @text_lines = text.lines
    @first = line
    @found = []
    @state = EXPR_BEG
    # What each open bracket is: whether a lambda's `do` may come, a loop's, and whether arguments without parentheses go on.
    @nests = [[false, false, false]]
    @space = false
  end

  def __tokens = @found

  private

  def __token(event, text)
    name = __name(event, text)
    from = lineno
    at = column
    breaks = text.count("\n")
    breaks -= 1 if text.end_with?("\n")
    last = breaks > 0 ? text.bytesize - text.b.rindex("\n", text.end_with?("\n") ? -2 : -1) - 1 : at + text.bytesize
    @found << [@found.size, name, text, [from, at, from + breaks, last].freeze].freeze
    __follow(event, text)
    @space = event == :sp || event == :ignored_nl
    @state = state
    text
  end

  def __beginning? = @state.anybits?(EXPR_BEG_ANY) || @state.allbits?(EXPR_ARG | EXPR_LABELED)

  # Whether an operator here stands before a value, where one between two values could stand too.
  def __before_value?
    return false if @state.anybits?(EXPR_FNAME | EXPR_DOT)

    __beginning? || (@state.anybits?(EXPR_ARG_ANY) && @space && !__next.match?(/\A\s/))
  end

  # The text after this token on its line.
  def __next
    line = @text_lines[lineno - @first]
    rest = line&.byteslice(column + @size, line.bytesize)
    rest.nil? || rest.empty? ? "\n" : rest.b
  end

  def __name(event, text)
    @size = text.bytesize
    case event
    when :kw then __keyword(text)
    when :op then __operator(text)
    when :ident then text.end_with?("?", "!") ? :tFID : :tIDENTIFIER
    when :backref then text.match?(/\A\$\d/) ? :tNTH_REF : :tBACK_REF
    when :backtick then @state.anybits?(EXPR_FNAME | EXPR_DOT) ? :"`" : :tXSTRING_BEG
    when :lparen
      if __beginning? then :tLPAREN
      elsif @space && @state.anybits?(EXPR_ARG_ANY) || @space && @state.allbits?(EXPR_END | EXPR_LABEL) then :tLPAREN_ARG
      else :"("
      end
    when :lbracket
      __beginning? || @state.anybits?(EXPR_ARG_ANY) && (@space || @state.anybits?(EXPR_LABELED)) ? :tLBRACK : :"["
    when :lbrace
      if @state.anybits?(EXPR_LABELED) then :tLBRACE
      elsif @state.anybits?(EXPR_ARG_ANY | EXPR_END | EXPR_ENDFN) then :"{"
      elsif @state.anybits?(EXPR_ENDARG) then :tLBRACE_ARG
      else :tLBRACE
      end
    else text == "\\" ? :backslash : NAMES[event] || text.to_sym
    end
  end

  def __operator(text)
    if BEFORE_VALUE.key?(text) && __before_value?
      return text == "-" && __next.match?(/\A\d/) ? :tUMINUS_NUM : BEFORE_VALUE[text]
    end
    case text
    when "::" then return :tCOLON3 if __beginning? || @state.anybits?(EXPR_CLASS) || @state.anybits?(EXPR_ARG_ANY) && @space
    when "..", "..." then return text == ".." ? :tBDOT2 : :tBDOT3 if __beginning?
    end
    return OPERATORS[text] if OPERATORS.key?(text)

    text.match?(/\A[^=!<>]+=\z|\A(?:<<|>>)=\z/) ? :tOP_ASGN : text.to_sym
  end

  def __keyword(text)
    case text
    when "if", "unless", "while", "until", "rescue"
      @state.anybits?(EXPR_BEG | EXPR_LABELED | EXPR_CLASS | EXPR_FNAME) ? :"keyword_#{text}" : :"modifier_#{text}"
    when "do"
      lambda, loop, arguments = @nests.last
      return :keyword_do if @state.anybits?(EXPR_FNAME)

      lambda ? :keyword_do_LAMBDA : loop ? :keyword_do_cond : arguments ? :keyword_do_block : :keyword_do
    when "defined?" then :keyword_defined
    when "__LINE__", "__FILE__", "__ENCODING__" then :"keyword#{text}"
    else :"keyword_#{text}"
    end
  end

  def __follow(event, text)
    nest = @nests.last
    case event
    when :sp, :comment, :ignored_nl, :embdoc_beg, :embdoc, :embdoc_end then return
    when :lparen, :lbracket, :lbrace, :embexpr_beg then @nests << [false, false, false]
    when :tlambeg
      nest[0] = false
      @nests << [false, false, false]
    when :rparen, :rbracket, :rbrace, :embexpr_end then @nests.pop if @nests.size > 1
    when :tlambda then nest[0] = true
    when :nl, :semicolon then nest[1] = nest[2] = false
    when :kw
      return if @state.anybits?(EXPR_FNAME | EXPR_DOT)

      case text
      when "while", "until", "for" then nest[1] = true if text == "for" || @state.anybits?(EXPR_BEG | EXPR_LABELED)
      when "do"
        if nest[0] then nest[0] = false
        elsif nest[1] then nest[1] = false
        else nest[2] = false
        end
      when "then", "and", "or", "if", "unless" then nest[2] = false
      end
    end
    # The first word of an argument that follows a method's name.
    nest[2] = true if @space && @state.anybits?(EXPR_ARG_ANY) && !%i[op kw comma period lbrace nl semicolon].include?(event)
  end
end
