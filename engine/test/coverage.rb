require "coverage"
require "tmpdir"
D = Dir.mktmpdir
at_exit { File.delete(*Dir["#{D}/*"]); Dir.rmdir(D) }
File.write("#{D}/a.rb", <<'RUBY')
# c
class Foo
  attr_reader :q
  def a(x, y = 1)
    if x
      y ? 1 : 2
    else
      while y > 0
        y -= 1
      end
    end
  end
  def b(x) = x&.size
  define_method(:c) { |z|
    case z
    when 1 then 5
    when 2, 3
      6
    end
  }
  def d(h)
    case h
    in [a, b] then a
    in { q: 1 }
      2
    else 3
    end
    case
    when h then 1
    else 2
    end
    return 1 unless h
    h[0] ||= 3
    x = [1,
      2]
    x.each do |i|
      next if i == 1
      p i if i == 3
    end
  end
  alias e b
  def never; 1; end
  eval("def zz\n 1\nend\nzz2 = 3", binding, "#{D}/ev.rb", 5)
  class_eval <<~R, __FILE__, __LINE__ + 1
    def gen(a)
      a ? 1 : 2
    end
  R
end
begin
  raise "x" if false
rescue => e
  1
ensure
  2
end
x = (1 if $a) || 2 && !$b
until x
  1
end
$o&.foo = 3
i = 0
while true
  i += 1
  break if i > 3
end
__END__
a
b
RUBY
def drive(o)
  o.a(1); o.a(nil, 3); o.b("x"); o.b(nil); o.e("q"); o.c(1); o.c(9); o.d([1, 2]); o.d({ q: 1 }); o.gen(1); o.zz
end
N = 0
[[], [:all], [{ lines: true }], [{ oneshot_lines: true }], [{ branches: true, methods: true }], [{ methods: true, eval: true, lines: true }]].each do |given|
  Object.send(:remove_const, :Foo) if defined?(Foo)
  GC.start
  Coverage.start(*given)
  load "#{D}/a.rb"
  drive(Foo.new)
  r = Coverage.peek_result
  show = ->(res) { res.each { |path, x| p File.basename(path); Hash === x ? x.each { |k, v| p k; Hash === v ? v.reject { |_, n| k == :methods && n == 0 }.sort_by(&:inspect).each { |y| p y } : p(v) } : p(x) } }
  show[r] if given != [] || true
  Coverage.suspend
  drive(Foo.new)
  p Coverage.peek_result.size == r.size, Coverage.state
  Coverage.resume
  p Coverage.result(stop: false, clear: true).size == r.size
  drive(Foo.new)
  show[Coverage.result]
  p Coverage.state
end
p Coverage.methods(false).sort, Coverage.line_stub("#{D}/a.rb")
