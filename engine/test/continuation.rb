# callcc: going back into frames that ended, and into built-ins that cannot be gone back into.
require "continuation"

p callcc { :plain }
p callcc { |k| k.call }
p callcc { |k| k.call(1, 2) }
p callcc { |k| k[3] }

def rounds
  n = 0
  k = callcc { |c| c }
  n += 1
  k.call(k) if n < 5
  n
end
p rounds

# A generator the old way.
def leaf(tree)
  out = []
  walk = lambda { |t| t.is_a?(Array) ? t.each { |x| walk.(x) } : callcc { |back| @next = back; @out.call(t) } }
  got = callcc { |c| @out = c; walk.(tree); :done }
  if got != :done
    out << got
    @seen = (@seen || []) << got
    @next.call
  end
  @seen
end
p leaf([1, [2, [3, 4]], 5])

# Ruby's ensure bodies do not run on the way.
def skips
  log = []
  callcc do |k|
    begin
      k.call
    ensure
      log << :ensure
    end
  end
  log
end
p skips

# A loop over a hash is counted again.
h = { 1 => 2, 3 => 4 }
k = nil
seen = []
h.each { |a, b| callcc { |c| k = c } unless k; seen << a }
if seen.size < 6
  k.call
end
p seen
h[5] = 6
p h

begin
  h = { 1 => 2 }
  h.each { callcc { |c| k = c } }
  h.clear
  k.call
rescue RuntimeError => e
  p e
end

def again(what)
  times = 0
  k = nil
  error = nil
  begin
    yield(lambda { callcc { |c| k ||= c } })
  rescue RuntimeError => e
    error = e
  end
  times += 1
  k.call if times < 3
  puts "#{what}: #{error.class} #{error&.message}"
end
o = Object.new
o.define_singleton_method(:to_ary) { @k.call; [1, 2] }
again("flatten") { |k| o.instance_variable_set(:@k, k); [0, [1], o].flatten }
again("sort") { |k| [3, 1, 2].sort { |a, b| k.call; a <=> b } }
again("sort_by") { |k| [3, 1, 2].sort_by { |a| k.call; a } }
again("permutation") { |k| [3, 1, 2].permutation { k.call } }
again("repeated_permutation") { |k| [3, 1, 2].repeated_permutation(2) { k.call } }
again("combination") { |k| [3, 1, 2].combination(2) { k.call } }
again("repeated_combination") { |k| [3, 1, 2].repeated_combination(2) { k.call } }
again("product") { |k| [3, 1, 2].product([1]) { k.call } }
again("max") { |k| [3, 1, 2].max(2) { |a, b| k.call; a <=> b } }
again("max of all") { |k| [3, 1, 2].max { |a, b| k.call; a <=> b } }
again("map") { |k| [3, 1, 2].map { k.call } }
again("each_slice") { |k| [3, 1, 2].each_slice(2) { k.call } }
again("inject") { |k| [3, 1, 2].inject { |a, b| k.call; a + b } }
again("times") { |k| 3.times { k.call } }

class Kept
  attr_accessor :k
  def marshal_dump = (k.call; nil)
end
again("Marshal") { |k| x = Kept.new; x.k = k; Marshal.dump(x) }

# From inside a nested call of a built-in to outside of it.
p([1, 2, 3].each { |x| callcc { |c| [9].flatten.sort { 0 }; c.call } })
r = callcc { |c| [2, 1].sort { c.call(:left) } }
p r

k = callcc { |c| c }
if k
  Thread.new { k.call rescue p $! }.join
  Fiber.new { k.call rescue p $! }.resume
  k.call(nil)
end
p Continuation.respond_to?(:new)
begin; Continuation.allocate; rescue => e; p e.class; end
begin; callcc; rescue LocalJumpError => e; p e.message; end
at_exit { p :last }
at_exit { @c.call(1) if (@n = @n.to_i + 1) < 3 }
at_exit { callcc { |c| @c = c }; p :first }
