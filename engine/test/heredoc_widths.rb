# How far a `<<~` heredoc is moved to the left: a line of nothing but spaces counts on to the next line, unless the text is raw.
def t(text)
  p eval(text)
rescue SyntaxError => e
  p e.class
end
one = 1
t "<<~A\n \n0\#{}\nA\n"
t "<<~A\n  \n  x\#{1}\n \n y\nA\n"
t "<<~'A'\n  \n  x\n \n y\nA\n"
t "<<~A\n\t\n x\nA\n"
t "<<~A\n   \n\tx\n\n    y\nA\n"
r = Random.new(5)
parts = [" ", "  ", "\t", "    ", "x", "\#{1}", "\\n", "\\t", "\n", "\n", "\n", "\r\n", "\\\n", "\\ "]
400.times do
  body = Array.new(r.rand(1..12)) { parts[r.rand(parts.size)] }.join
  ["A", "'A'", "\"A\""].each { |q| t "<<~#{q}\n#{body}\nA\n" }
end
two = "<<~A\n  a\n  \#{<<~B}\n \n    b\nB\n   \n c\nA\n"
t two
# A parameter used in its own default.
def z(text)
  RubyVM::InstructionSequence.compile(text)
  p :right
rescue SyntaxError => e
  p e.message.lines[0]
end
z "def f(v = b { v }) end"
z "def f(v = b { || v }) end"
z "def f(v = b { |v| v }) end"
z "def f(v: [b { |x| x }, v]) end"
z "def f(v = [v, b { |x| x }]) end"
z "def f(v = -> { v }) end"
z "def f(v = ->(x) { v }) end"
z "def f(v = (def v.x(v) = v; 1)) end"
z "def f(v = (def x(v) = v; v)) end"
z "def f(v = (class << v; end)) end"
z "def f(v = (v += 1)) end"
z "def f(v = (v ||= 1)) end"
z "def f(v = (v = 1)) end"
# `retry` in places where only the compiler minds it.
z "begin; rescue; begin; 1; ensure; retry; end; end"
z "begin; rescue; begin; 1; rescue; 2; else; retry; end; end"
z "begin; rescue; else; begin; rescue; else; retry; end; end"
z "begin; rescue; proc { retry }; end"
z "begin; rescue; def x; retry; end; end"
z "nil rescue retry"
