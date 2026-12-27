# What a SyntaxError says, in CRuby's own words. The parts after "unexpected" need Ripper, which is built apart, so a run without
# it is told by the first lines alone.
def said(text) = (RubyVM::InstructionSequence.compile(text, "f"); nil) rescue $!
def said(text)
  RubyVM::InstructionSequence.compile(text, "f")
  nil
rescue SyntaxError => e
  e.message.lines.map(&:chomp)
end
["alias a", "a, b&.c = 1", "self = 1", "class foo; end", "$1 = 2", "    foo(bar) + (  1, 2)", "é = 1 + 2 +  ) * 3 # éééééééééééééééééééééééééééééé"].each do |text|
  lines = said(text)
  p lines[0][/\A.*?(?=, expecting|\z)/], lines.drop(1)
end
def z; p yield; rescue SyntaxError => e; p e.message; end
z { eval("def foo(var = defined?(var)) var end; foo") }
z { eval("def foo(var = var) var end; foo") }
z { eval("def foo(var: var) var end; foo") }
z { eval("def foo(a = (b = a; b)) a end; foo") }
z { eval("->(x = x) { x }.()") }
z { eval("def q1; begin raise; ensure return; end and self; end; q1") }
z { eval("def q2; x = (begin; 1; ensure; return 5; end); end; q2") }
