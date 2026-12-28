# Tail calls, when code is compiled with them, and the lines of a trace that enumerators leave.
def compiled(text, **options) = RubyVM::InstructionSequence.new("proc { |c| c.class_eval { #{text} } }", "tail", "tail", 1, **options).eval
on = { tailcall_optimization: true, trace_instruction: false }
holder = Class.new
compiled(<<~RUBY, **on)[holder]
  def down(n) = n < 1 ? :ok : down(n - 1)
  def lines(n) = n == 0 ? caller(0).size : lines(n - 1)
  def kept(n)
    n == 0 ? caller(0).size : kept(n - 1)
  rescue
    nil
  end
  def passes(n, *rest, key: 1, &block) = n == 0 ? [rest, key, block.call] : passes(n - 1, *rest, n, key: key + 1, &block)
  def plus(n) = n == 0 ? 0 : 1 + plus(n - 1)
RUBY
o = holder.new
p o.down(200_000), o.lines(5) - o.lines(0), o.kept(5) - o.kept(0), o.passes(3) { :block }, o.plus(50)
plain = Class.new
compiled("def lines(n) = n == 0 ? caller(0).size : lines(n - 1)")[plain]
p plain.new.lines(5) - plain.new.lines(0)

def names = p(caller(1).map { |l| l[/`(.*)'/, 1] }.grep_v(/main/))
[1].map.map { names }
[1].map.each { names }
[1].each.map { names }
[1].each.with_index { names }
[1].map.with_index { names }
[1].each_with_index.map { names }
[1].each_slice(2).map { names }
[3].each.with_index(1).map { names }
"a".each_char.map { names }
def steps
  return to_enum(__method__) unless block_given?

  raise "gone"
end
begin; steps.next; rescue => e; p e.backtrace.map { |l| l[/[^\/]*\z/] }; end
p Thread.to_enum(:each_caller_location).to_a.map(&:label)
begin; Thread.to_enum(:each_caller_location).next; rescue StopIteration; p :none; end
