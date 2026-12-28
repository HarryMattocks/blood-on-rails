# Verify TracePoint enable/disable caching, unfinished Fiber collection,
# and mortal dynamic symbols in Marshal.load and String#%.

# 1. TracePoint repeatedly toggled with changing event masks still fires accurately.
def tp_add(a, b); a + b; end
seen = []
tp_call = TracePoint.new(:call) { |t| seen << [:c, t.method_id] if t.method_id == :tp_add }
tp_ret  = TracePoint.new(:return) { |t| seen << [:r, t.method_id, t.return_value] if t.method_id == :tp_add }
30.times do |i|
  if i.even?
    tp_call.enable { tp_add(i, 1) }
  else
    tp_ret.enable { tp_add(i, 2) }
  end
end
p [seen.size, seen.first(4), seen.last(2)]

# 2. Unfinished fibers collected cleanly.
200.times do |i|
  f = Fiber.new { x = "fib_#{i}"; Fiber.yield(x); x }
  f.resume
end
GC.start
p :fibers_ok

# 3. Marshal.load and String#% dynamic symbols are GC-able (mortal).
GC.start
s0 = Symbol.all_symbols.size
500.times do |i|
  s = "mload_sym_#{i}".to_sym
  Marshal.load(Marshal.dump(s))
end
500.times do |i|
  k = "fmt_sym_#{i}".to_sym
  h = { k => i }
  "%{fmt_sym_#{i}}" % h
end
GC.start
s1 = Symbol.all_symbols.size
p (s1 - s0 < 50)
