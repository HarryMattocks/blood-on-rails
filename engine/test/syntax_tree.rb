# RubyVM::AbstractSyntaxTree with the switches ruby/spec has nothing on, and code whose text is kept.
AST = RubyVM::AbstractSyntaxTree
def show(node) = AST::Node === node ? [node.type, node.first_lineno, node.first_column, node.last_lineno, node.last_column, *node.children.map { |c| show(c) }] : node
begin
  require "ripper"
rescue LoadError
end
if defined?(Ripper)
  AST.parse("foo -1 if a && !b # hi\n%w[a b].each { |y| puts \"a\#{y}b\" }\nx = {a: 1}; ->(z) { z }; X::Y; ::X\n", keep_tokens: true).all_tokens.each { |t| p t }
  p AST.parse("a\nfoo(1)", keep_tokens: true).children[2].children[1].tokens
end
["def m\n  m2\n", "if a\n  b\nelse", "case a\nwhen 1\n", "class C", "m 1 do\n  a\n"].each { |text| p show(AST.parse(text, error_tolerant: true)) }
p show(AST.parse("\u{feff}nil"))
["break", "def m; next; end", "yield", "class C; yield 1; end", "retry"].each do |text|
  AST.parse(text)
rescue SyntaxError => e
  puts e.message
end
at_exit { p :last }
def forks
  pid = fork do
    at_exit { p $!.class }
    $stderr.reopen($stdout)
    break
  end
  p Process.wait2(pid)[1].exitstatus
end
forks
kanji = "\x82\xa0".dup.force_encoding("cp932")
['"X" "\u1234"', '/#{"\u1234"}#{"X"}/', '/#{"\u1234"}#{"X"}#{1}/'].each do |text|
  eval(text.dup.force_encoding("cp932").gsub("X", kanji))
rescue SyntaxError => e
  puts e.message
end
odd = Object.new
odd.instance_variable_set(:@a, "\u3042")
odd.instance_variable_set("@\u3046".encode("euc-jp"), 2)
puts odd.inspect.sub(/0x\h+/, "")
p AST.parse("1\n__END__\nx\n", keep_script_lines: true).script_lines
RubyVM.keep_script_lines = true
p show(AST.of(eval("\nproc { |a| a + 1 }")))
p RubyVM::InstructionSequence.compile("1\n2").script_lines
RubyVM.keep_script_lines = false
p RubyVM::InstructionSequence.compile("1\n2").script_lines
begin
  AST.of(eval("\nproc { |a| a + 2 }"))
rescue ArgumentError => e
  p e
end
