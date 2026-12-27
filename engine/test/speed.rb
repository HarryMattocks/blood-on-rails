def fib(n) = n < 2 ? n : fib(n - 1) + fib(n - 2)
def t(name)
  yield
end
t("fib") { p fib(27) }
t("while") { i = 0; s = 0; while i < 5_000_000; s += i; i += 1; end; p s }
t("blocks") { s = 0; 1_000_000.times { |x| s += x }; p s }
t("alloc") { a = nil; i = 0; while i < 1_000_000; a = [i, "x"]; i += 1; end; p a }
t("hash") { h = {}; i = 0; while i < 300_000; h["k#{i}"] = i; i += 1; end; p h.size, h["k77"] }
