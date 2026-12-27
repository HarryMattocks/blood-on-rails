# What the core library asks of a program's objects when it raises, hashes, compares and shows them, and what it still
# calls after a program reopened a core class: the same as C, which calls some things by name and others never.

$log = []
# Things that answer as other things do, and say when they are asked.
class Like
  def initialize(l, **answers) = (@l = l; @answers = answers)
  def respond_to_missing?(name, all) = ($log << "#{@l}.respond_to_missing?(#{name.inspect}, #{all})"; @answers.key?(name))
  def method_missing(name, *args) = @answers.key?(name) ? ($log << "#{@l}.#{name}"; @answers[name]) : super
end
def run(label)
  $log = []
  r = begin; yield; rescue Exception => e; e.class; end
  puts "#{label}: #{$log.join(" ")} => #{r.inspect}"
end
# An error class with its own backtrace and set_backtrace is asked when it is raised.
class Traced < StandardError
  def backtrace = ($log << "backtrace"; super)
  def set_backtrace(lines) = ($log << "set_backtrace(#{lines.class}:#{lines[0].class})"; super)
end
class Kept < StandardError
  def backtrace = ($log << "backtrace"; ["mine:1"])
end
run("raise traced") { raise Traced, "x" }
run("raise kept") { begin; raise Kept, "x"; rescue => e; [e.backtrace, e.backtrace_locations]; end }
run("native raise") { begin; Integer("zz"); rescue => e; e.backtrace.size > 0; end }
class Bad < StandardError; def backtrace = 5; end
run("raise bad") { raise Bad }
# Keys: strings of any class, numbers and symbols are hashed without being asked; anything else is asked.
class Word < String; def hash = ($log << "Word#hash"; 1); def eql?(o) = ($log << "Word#eql?"; super); end
class Key; def hash = ($log << "Key#hash"; 7); def eql?(o) = ($log << "Key#eql?"; true); end
run("string subclass key") { h = { Word.new("a") => 1 }; [h[Word.new("a")], h["a"], h.key?(Word.new("b"))] }
run("object key") { h = { Key.new => 1 }; h[Key.new] }
run("array hash asks") { [Word.new("a"), Key.new].hash.class }
run("uniq") { [Word.new("a"), Word.new("a"), "a"].uniq.size }
run("tally") { [Key.new, Key.new].tally.values }
run("group_by") { [1, 2].group_by { Key.new }.size }
# ---- asked as C asks ----
$log = []
span = Like.new("span", begin: 1, end: 2, exclude_end?: false)
run("clamp") { 5.clamp(span) }
run("sum of a range-like") { e = Object.new; e.extend(Enumerable); def e.each = yield(1); def e.begin = ($log << "begin"; 1); def e.end = ($log << "end"; 3); def e.exclude_end? = ($log << "exclude_end?"; false); e.sum }
run("string index") { "hello"[span] }
run("string byteslice") { "hello".byteslice(span) }
run("array index") { [1, 2, 3][span] }
sized = Object.new
sized.extend(Enumerable)
def sized.each = (yield 1; yield 2; yield 3)
def sized.size = ($log << "size"; 3)
run("each_slice size") { sized.each_slice(2).to_a }
run("each_cons size") { sized.each_cons(2).to_a }
run("each_cons too long") { sized.each_cons(5).to_a }
run("zip") { sized.zip([1], Like.new("walk", each: nil)) }
run("zip arrays first") { [1].zip(Like.new("list", to_ary: [5])) }
run("inject symbol") { sized.inject(Like.new("op", to_str: "+")) }
run("min count first") { sized.min("x") }
run("max_by count first") { sized.max_by("x") { 1 } }
run("first") { sized.first(Like.new("n", to_int: 2)) }
run("combination") { [1, 2].combination("x") }
run("permutation") { [1, 2].permutation(1, 2).class }
run("cycle") { [1, 2].cycle("x").class }
run("range last") { [(3..1).last(0, 2), ((1..3).last(0, 2) rescue $!.message)] }
run("range min") { [(1..3).min(2), ((1..3).min(nil) rescue $!.class), (1...3).min, (3..1).min] }
run("range %") { [((1..3) % 2).to_a, ((1..3).send(:%) rescue $!.message)] }
run("each_line") { ["a".each_line(1, 2, 3).class, ("a".each_line(1, 2, 3) { } rescue $!.class)] }
run("error ==") { [RuntimeError.new("a") == RuntimeError.new("a"), RuntimeError.new("a") == Like.new("e", exception: RuntimeError.new("a")), RuntimeError.new("a") == 5] }
run("raise text") { raise Like.new("t", to_str: "said") }
run("allocate") { c = Class.new; def c.respond_to?(n, all = false) = ($log << "respond_to?(#{n.inspect}, #{all})"; n != :allocate && super); c.allocate }
run("hash default_proc") { h = {}; h.default_proc = Like.new("p", to_proc: proc { 1 }); h[1] }
run("dig") { [Like.new("d", dig: 7)].dig(0, 1) }
run("proc new") { Proc.new(1) { } }
run("struct keys") { Struct.new(:a).new(1).deconstruct_keys(nil) { 1 } }
run("integer bits") { 0b1010[span] }
run("to_enum name") { [1].to_enum(Like.new("m", to_str: "each")).to_a }
run("to_enum no name") { [1].to_enum(5) }
run("float floor") { 1.5.floor(Like.new("d", to_int: 0)) }
run("integer to_s") { [(5.to_s(1, 2) rescue $!.message), 5.to_s(2)] }
run("try_convert") { [Integer.try_convert(Like.new("i", to_int: 3)), Integer.try_convert("3")] }
run("step") { 1.step(3, Like.new("s", ">": true, coerce: [1, 1])).class }
class Wide < Proc; end
run("proc subclass") { Wide.new { }.inspect[0, 7] }
class Module; alias plain_le <=; end
class Kind; def self.<=(o) = ($log << "Kind.<="; plain_le(o)); end
run("module compare") { [Kind < Object, Kind <=> Object, Kind > Kind, Kind >= Kind, Kind.include?(Kernel), Kind <= Object] }
counted = [1, 2].each_with_index
def counted.each(*) = ($log << "enum each"; super)
def counted.next_values = ($log << "next_values"; super)
def counted.dup = ($log << "dup"; super)
run("enumerator") { [counted.with_index(1).to_a, counted.next, counted.each(1).class] }
class Named; def self.to_s = "Named!"; def self.name = "named"; end
run("conversion names the class") { ([1] + Named.new rescue $!.message) }
run("Integer names the class") { ([1].first(Named.new) rescue $!.message) }
run("String names the class") { ("a" + Named.new rescue $!.message) }
class Symbol; def to_str = to_s; end
run("symbol to_str") { ["a" + :b, ["a", :b].join("-"), File.join("a", :b), "ab".start_with?(:a)] }
class NilClass; def to_ary = [7, 8]; end
run("nil to_ary") { a, b = nil; [a, b, [[1], nil].flatten, [1] + nil] }

# Reopened classes: what C calls by name runs, what it does itself does not.
class Integer
  eq, cmp, hsh, ins = instance_method(:==), instance_method(:<=>), instance_method(:hash), instance_method(:inspect)
  define_method(:==) { |o| $log << "Integer#=="; eq.bind_call(self, o) }
  define_method(:<=>) { |o| $log << "Integer#<=>"; cmp.bind_call(self, o) }
  define_method(:hash) { $log << "Integer#hash"; hsh.bind_call(self) }
  define_method(:inspect) { $log << "Integer#inspect"; ins.bind_call(self) }
end
run("include?") { [1, 2].include?(2) }
run("index") { [1, 2].index(3) }
run("array ==") { [1, 2] == [1, 3] }
run("sort") { [2, 1].sort }
run("max") { list = [2, 1]; list.max }
run("inspect") { [1, nil].inspect }
run("p interpolation") { "#{[1]}" }
run("int key") { { 1 => 2 }[1] }
run("array hash") { [1].hash.class }
run("uniq ints") { [1, 1].uniq }
run("delete") { [1, 2].delete(2) }
run("count") { [1, 2].count(1) }
run("each_with_index") { [5].each_with_index.to_a }
run("times") { 2.times { } }
class NilClass; ins = instance_method(:inspect); define_method(:inspect) { $log << "nil#inspect"; ins.bind_call(self) }; end
class Float; ins = instance_method(:inspect); define_method(:inspect) { $log << "Float#inspect"; ins.bind_call(self) }; end
run("nil inspect") { [nil, 1.5].inspect }
run("hash inspect") { { nil => 1.5 }.inspect }
class String
  eq = instance_method(:==); define_method(:==) { |o| $log << "String#=="; eq.bind_call(self, o) }
  h = instance_method(:hash); define_method(:hash) { $log << "String#hash"; h.bind_call(self) }
  e = instance_method(:eql?); define_method(:eql?) { |o| $log << "String#eql?"; e.bind_call(self, o) }
end
run("str include?") { ["a", "b"].include?("b") }
run("str key") { { "a" => 1 }["a"] }
run("str array hash") { ["a"].hash.class }
run("str uniq") { %w[a a].uniq }
run("str array eql") { ["a"].eql?(["a"]) }
run("str - ") { %w[a b] - %w[b] }
module Loud; def each(&b) = ($log << "Loud#each"; super); end
Array.prepend(Loud)
run("prepended each map") { [1].map { _1 } }
run("prepended each each_slice") { [1, 2].each_slice(1).to_a }
run("prepended each min_by") { [1, 2].min_by { _1 } }
run("prepended each include") { [1, 2].each_entry.to_a }

