# Which of a program's methods the core library calls: the ones C calls by name, as often and in the same order, and none
# of the ones C has its own function for.

$log = []
$on = false
def note(x)
  return unless $on

  $on = false
  $log << x
  $on = true
end

# Every public method of a class, and the hooks the library calls by name, noted and passed on.
HOOKS = %i[initialize initialize_copy respond_to_missing? method_missing]
def noting(target, names, tag = "")
  names.each do |m|
    target.send(:define_method, m) do |*a, **k, &b|
      note(Symbol === a[0] ? "#{tag}#{m}(#{a[0].inspect})" : "#{tag}#{m}")
      super(*a, **k, &b)
    end
    target.send(:private, m) if HOOKS.include?(m)
  end
end

def run(label)
  $log = []
  result = nil
  catch(:stop) do
    $on = true
    begin
      result = yield
    rescue Exception => e
      $on = false
      result = e.class
    end
  end
  $on = false
  puts "#{label}: #{$log.join(" ")}#{" => #{result}" if Class === result}"
end

def subclass(base)
  sub = Class.new(base)
  noting(sub, (base.public_instance_methods | HOOKS) - %i[__send__ __id__ object_id instance_eval instance_exec])
  noting(sub.singleton_class, %i[new allocate [] === == name to_s inspect hash], ".")
  sub
end

# ---- a subclass that defines everything again ----
A = subclass(Array)
list = -> { A.new([3, 1, 2]) }
run("array each") { list.().each { } }
run("array map") { list.().map { |x| x } }
run("array map!") { list.().map! { |x| x } }
run("array select") { list.().select { true } }
run("array fill") { list.().fill { |i| i } }
run("array uniq!") { list.().uniq! { 1 } }
run("array sort_by!") { list.().sort_by! { |x| x } }
run("array take_while") { list.().take_while { true } }
run("array drop_while") { list.().drop_while { true } }
run("array minmax") { list.().minmax }
run("array bsearch") { list.().bsearch { |x| x >= 2 } }
run("array chunk_while") { list.().chunk_while { true }.to_a }
run("array combination") { list.().combination(2) { } }
run("array permutation") { list.().permutation(2) { } }
run("array product") { list.().product([1]) { } }
run("array cycle") { list.().cycle(1) { } }
run("array each_slice") { list.().each_slice(2) { } }
run("array each_cons") { list.().each_cons(2) { } }
run("array max_by") { list.().max_by { |x| x } }
run("array sum") { list.().sum }
run("array inject") { list.().inject(:+) }
run("array to enumerator") { list.().each_with_index.to_a }
run("array inspect") { list.().inspect }
run("array to_s") { list.().to_s }
run("array * array") { list.() * list.() }
run("array [array]") { list.()[list.()] }
run("array first(array)") { list.().first(list.()) }
run("Array[]") { A[1, 2] }
run("Array.new") { A.new(2) { 1 } }
run("Array.allocate") { A.allocate }
run("Array()") { Array(list.()) }

H = subclass(Hash)
hash = -> { H[1, 2, 3, 4] }
run("hash each") { hash.().each { } }
run("hash select") { hash.().select { true } }
run("hash reject!") { hash.().reject! { true } }
run("hash any?") { hash.().any? { false } }
run("hash merge") { hash.().merge({ 1 => 5 }) { |_, a, _| a } }
run("hash transform_keys!") { hash.().transform_keys! { |k| k + 10 } }
run("hash transform_values") { hash.().transform_values { |v| v } }
run("hash fetch_values") { hash.().fetch_values(1, 3) }
run("hash to_proc") { hash.().to_proc.(1) }
run("hash flatten") { hash.().flatten(2) }
run("hash to_h") { hash.().to_h { |k, v| [v, k] } }
run("hash inspect") { hash.().inspect }
run("hash min_by") { hash.().min_by { |k, _| k } }

S = subclass(Struct.new(:a, :b))
run("struct each") { S.new(1, 2).each { } }
run("struct select") { S.new(1, 2).select { true } }
run("struct each_pair") { S.new(1, 2).each_pair { } }
run("struct to_h") { S.new(1, 2).to_h { |k, v| [k, v] } }
run("struct map") { S.new(1, 2).map { |x| x } }
run("struct inspect") { S.new(1, 2).inspect }
run("struct ==") { S.new(1, 2) == S.new(1, 2) }
run("struct dup") { S.new(1, 2).dup }
D = subclass(Data.define(:a, :b))
run("data with") { D.new(1, 2).with(a: 3) }
run("data to_h") { D.new(1, 2).to_h { |k, v| [k, v] } }
run("data inspect") { D.new(1, 2).inspect }

# ---- one object that defines everything again ----
one = [3, 1, 2]
noting(one.singleton_class, (Array.public_instance_methods | HOOKS) - %i[__send__ __id__ object_id instance_eval instance_exec])
run("one map") { one.map { |x| x } }
run("one select") { one.select { true } }
run("one minmax") { one.minmax }
run("one each_slice") { one.each_slice(2).to_a }
run("one join") { one.join("-") }

# ---- objects that are asked ----
class Probe
  def initialize(l) = @l = l
  %i[== eql? hash <=> === to_s inspect class is_a? kind_of? instance_of? nil? ! != equal? frozen? freeze dup respond_to?].each do |m|
    define_method(m) do |*a|
      note("#{@l}.#{m}#{"(#{a[0].inspect})" if Symbol === a[0]}")
      super(*a)
    end
  end
  def respond_to_missing?(m, p) = (note("#{@l}.respond_to_missing?(#{m.inspect})"); super)
end
a, b, c = Probe.new("a"), Probe.new("b"), Probe.new("c")
run("probe include?") { [a, b].include?(c) }
run("probe index") { [a, b].index(b) }
run("probe uniq") { [a, b, a].uniq }
run("probe -") { [a, b] - [b] }
run("probe hash key") { { a => 1 }[b] }
run("probe inspect") { [a, { b => c }].inspect }
run("probe join") { [a, b].join }
run("probe flatten") { [a, [b]].flatten }
run("probe first(n)") { [1, 2].first(a) }
run("probe [] index") { [1, 2][a] }
run("probe * ") { [1, 2] * a }
run("probe zip") { [1, 2].zip(a) }
run("probe Array()") { Array(a) }
run("probe String()") { String(a) }
run("probe Integer()") { Integer(a) }
run("probe format") { format("%s %p", a, b) }
run("probe interpolation") { "#{a}" }
run("probe ==") { [a] == [b] }
run("probe eql?") { [a].eql?([b]) }
run("probe hash") { [a, b].hash }
run("probe sort") { [a, b].sort }
run("probe max") { pair = [a, b]; pair.max }
run("probe compact") { [a, nil, b].compact }
run("probe dup") { [a, b].dup }
run("probe select") { [a, b].select { |x| x } }
run("probe case") { case a when b then 1 end }
run("probe struct") { Struct.new(:x).new(a) == Struct.new(:x).new(b) }
run("probe range") { (1..a) }
run("probe raise") { raise a }
run("probe instance_variable") { o = Object.new; o.instance_variable_set(:@x, a); o.inspect }

# A number that says it is an Integer, as durations do, is still not one to the library.
class Span
  def initialize(n) = @n = n
  def is_a?(c) = c == Integer || super
  alias kind_of? is_a?
  def instance_of?(c) = c == Integer || super
  def class = Integer
  def nil? = true
  def ! = true
  def equal?(_) = true
  def frozen? = true
  def to_int = @n
  def coerce(o) = [o, @n]
end
span = Span.new(2)
p [1, 2, 3].first(span), [1, 2, 3][span], [1, 2, 3].take(span), "abc" * span, 5 + span, [span].compact.size
p [1, 2, 3].sum(span) rescue p $!.class
p Integer === span, span.dup.equal?(span), [span].flatten.size, [span, nil].index(nil), (1..3).step(span).to_a
p((Integer(span)), Array(span).size, [3, 4].rotate(span), [1, [2, [3]]].flatten(span))
p format("%d", span), [4, 5].values_at(span), [1, 2, 3].each_slice(span).to_a, 7.pow(span), 7.fdiv(span)

# What has no methods at all is only passed along.
class Blank < BasicObject
  def method_missing(name, *) = ::Kernel.raise(::NoMethodError, "asked for #{name}")
end
blank = Blank.new
kept = [blank, 1].select { true }
p kept.size, [blank].compact.size, [blank, blank].uniq { 1 }.size, [[blank]].flatten.size, [blank].first(1).size, ({ 1 => blank }).values.size
p [blank].map { 1 }, [blank].each_with_index.map { |_, i| i }, [blank].zip([1]).size, [blank].dup.size, [blank].reverse.size, [blank].rotate.size
p [blank].each_slice(1).to_a.size, [blank].partition { true }.map(&:size), [blank].group_by { 1 }.keys, [blank].cycle.first(2).size
p Struct.new(:a).new(blank).to_a.size, Struct.new(:a).new(blank).each.to_a.size, (blank.equal?(blank)), (Blank === blank)

# `super` from a method the class defines again gets the built-in, not itself.
class Shown; def initialize = @a = 1; def inspect = "<#{super.sub(/0x\h+/, "")}>"; def to_s = "(#{super.sub(/0x\h+/, "")})"; end
class List < Array; def inspect = "list#{super}"; def to_s = "text#{super}"; def ==(o) = super; def hash = super; def each = super; end
class Table < Hash; def inspect = "table#{super}"; def to_s = "text#{super}"; def [](k) = super; def each = super; end
class Text < String; def inspect = "text#{super}"; def to_s = super; def ==(o) = super; end
p Shown.new, Shown.new.to_s, List[1, 2], List[1].to_s, Table[1, 2], Table[1, 2].to_s, Text.new("a"), [List[1]], { Table[1, 2] => Text.new("b") }
p List[1] == List[1], List[1].hash == [1].hash, List[1, 2].map { _1 }, Table[1, 2][1], Table[1, 2].map { _1 }, Text.new("a") == "a"

# Readers and writers count their arguments.
class Pair; attr_accessor :a; end
pair = Pair.new
[-> { pair.a(1) }, -> { pair.send(:a=) }, -> { pair.send(:a=, 1, 2) }, -> { pair.a(k: 1) }, -> { pair.send(:a=, k: 1) }, -> { pair.a(**{}) }].each do |f|
  p f.()
rescue ArgumentError => e
  p e.message
end
point = Struct.new(:x).new(1)
[-> { point.x(1) }, -> { point.send(:x=) }, -> { point.send(:x=, 1, 2) }].each do |f|
  p f.()
rescue ArgumentError => e
  p e.message
end

# A class reopened to redefine what the library uses on its own values.
class Integer
  plus, less, same = instance_method(:+), instance_method(:<), instance_method(:==)
  define_method(:+) { |o| note("Integer#+"); plus.bind_call(self, o) }
  define_method(:<) { |o| note("Integer#<"); less.bind_call(self, o) }
  define_method(:==) { |o| note("Integer#=="); same.bind_call(self, o) }
end
class Array
  push, size, at = instance_method(:<<), instance_method(:size), instance_method(:[])
  define_method(:<<) { |o| note("Array#<<"); push.bind_call(self, o) }
  define_method(:size) { note("Array#size"); size.bind_call(self) }
  define_method(:[]) { |*a| note("Array#[]"); at.bind_call(self, *a) }
end
run("reopened each") { [3, 1, 2].each { } }
run("reopened map") { [3, 1, 2].map { |x| x } }
run("reopened select") { [3, 1, 2].select { true } }
run("reopened each_slice") { [3, 1, 2].each_slice(2) { } }
run("reopened each_with_index") { [3, 1, 2].each_with_index { } }
run("reopened hash each") { { 1 => 2 }.each { } }
run("reopened zip") { [3, 1].zip([1, 2]) }
run("reopened upto") { 1.upto(3) { } }
run("reopened group_by") { [3, 1].group_by { |x| x } }
run("reopened partition") { [3, 1].partition { |x| x } }
run("reopened struct") { Struct.new(:a, :b).new(1, 2).select { true } }
run("reopened string") { "a-b".split("-").join("+").center(9).each_char.to_a }
run("reopened range") { ("a".."c").each_slice(2).to_a }
run("reopened sort_by") { [3, 1, 2].sort_by { |x| -x } }
run("reopened flat_map") { [3, 1].flat_map { |x| [x] } }
run("reopened each_cons") { [3, 1, 2].each_cons(2).to_a }
