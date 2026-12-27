# `new` is a line of its own.
class A; def initialize; @c = caller_locations.first.label; @d = caller; end; attr_reader :c, :d; end
def x = A.new
a = x
p a.c, a.d
p A.new.c
b = Class.new { attr_reader :c; def initialize; @c = caller_locations.first.label =~ /new/; end }.new
p b.c
def hc?
  Class.new {
    attr_reader :c

    def initialize
      @c = caller_locations.first.label =~ /new/
    end
  }.new.c
end
p hc?, (-> { hc? }.call)
3.times { p hc? }
class E1 < StandardError; def initialize(a) = (super("m #{a}"); $c = caller); end
begin; raise E1.new(1); rescue => e; p e.backtrace, $c; end
begin; raise E1, 1; rescue => e; p e.backtrace, $c; end
class T1; def initialize = raise("x"); end
begin; T1.new; rescue => e; p e.backtrace; end
begin; [1].map { T1.new }; rescue => e; p e.backtrace; end
begin; T1.send(:new); rescue => e; p e.backtrace; end
begin; T1.method(:new).call; rescue => e; p e.backtrace; end
class T2 < T1; def self.new(*) = super; end
begin; T2.new; rescue => e; p e.backtrace; end
S1 = Struct.new(:a) { def initialize(x) = raise("s") }
begin; S1.new(1); rescue => e; p e.backtrace; end
begin; Regexp.new("("); rescue => e; p e.backtrace; end
begin; T1.new(1); rescue => e; p e.backtrace; end
begin; Enumerator.new; rescue => e; p e.backtrace; end
def (Class.new { def initialize = (@x = caller(0)); attr_reader :x }).zz = 1
p Class.new { def initialize = (@x = caller(0)); attr_reader :x }.new.x
