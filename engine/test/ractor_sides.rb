# What ends with a ractor, and what only the main one may do.
$VERBOSE = nil
r = Ractor.new do
  q = Thread::Queue.new
  Thread.new { q << 1; loop {} }
  Thread.new { q << 1; sleep }
  2.times { q.pop }
  :ended
end
p r.take
p Ractor.new { t = Thread.current; Thread.new { t.kill }.join }.take
p Ractor.new { ObjectSpace.each_object(String).all? { |s| Ractor.shareable?(s) } }.take
kept = "kept"
p Ractor.new(kept.object_id) { |id| ObjectSpace._id2ref(id) rescue $!.class }.take
autoload :Nowhere, "nowhere"
p Ractor.new { Nowhere rescue $!.class }.take
begin
  Ractor.new { s = "x"; trap(:INT) { p s } }.take
rescue Ractor::RemoteError => e
  p e.cause
end
class Shared
  class << self
    attr_accessor :name_, :list
    def own = @list
  end
end
Shared.name_ = "frozen".freeze
Shared.list = [1]
p Ractor.new { [Shared.name_, (Shared.list rescue $!.class), (Shared.own rescue $!.class), begin; Shared.name_ = "y"; rescue Ractor::Error; $!.class; end] }.take
Ractor.current << 1 << 2
a = []
Ractor.receive_if { |m| (Ractor.receive rescue a << [$!.class, m]); true }
p a, Ractor.receive
class Odd < Numeric; def /(other) = 1; end
p Ractor.shareable?(Ractor.make_shareable(Complex(Odd.new, 0)))
