I = RubyVM::InstructionSequence
require "tmpdir"
def t; r = yield; p r; rescue Exception => e; p e.class, e.message.lines.first; end
t { I.compile }
t { I.compile(1) }
t { I.compile("1", 2) }
t { I.compile("1", nil, nil, nil, 3) }
t { I.compile("1", nil, nil, nil, 3, 4) }
t { I.compile("1", nil, nil, nil, nil, frozen_string_literal: true) }
t { I.compile("'a'.frozen?", frozen_string_literal: true).eval }
t { I.compile("# frozen_string_literal: false\n'a'.frozen?", frozen_string_literal: true).eval }
t { I.compile("__LINE__", nil, nil, 2**40) }
t { I.compile("__LINE__", nil, nil, -3).eval }
t { I.compile("a\0b") }
t { I.compile("1", "a\0b") }
t { I.compile_file("/nope.rb") }
t { I.compile_file(3) }
t { I.compile_option = 3 }
t { I.of(3) }
t { I.of(method(:puts)) }
t { I.of(proc { 1 }).label }
t { I.allocate }
t { I.new("1").eval }
t { I.compile("a = 1; binding.local_variables").eval }
t { I.compile("raise 'x'", "f.rb", "/g.rb", 3).eval }
begin; I.compile("raise 'x'", "f.rb", "/g.rb", 3).eval; rescue => e; p e.backtrace, e.backtrace_locations[0].absolute_path; end
t { I.compile("def self.zz = 1; self").eval }
t { I.compile("private def zq = __dir__; zq", "f.rb", "/q/g.rb").eval }
Dir.mktmpdir do |d|
  File.write("#{d}/a.rb", "# encoding: euc-jp\np __FILE__ == '#{d}/a.rb', __dir__ == '#{d}', ''.encoding, DATA.read rescue p $!.class\n__END__\nxx")
  i = I.compile_file("#{d}/a.rb")
  p i.label, i.path == "#{d}/a.rb"
  i.eval
  File.write("#{d}/b.rb", "$loaded = __FILE__\ndef bb = :bb\n")
  File.write("#{d}/c.rb", "$loaded = 'not asked'\n")
  class << I
    def load_iseq(path)
      ($asked ||= []) << File.basename(path)
      return nil if path.end_with?("c.rb")
      return 5 if path.end_with?("d.rb")
      compile("$loaded = [__FILE__, 'instead', self, binding.local_variables]; def cc = :cc", path, path)
    end
  end
  require "#{d}/b.rb"
  p $loaded[1..], (cc rescue p($!)), $asked
  load "#{d}/c.rb"
  p $loaded, $asked
  load "#{d}/b.rb", true
  p $asked
  class << I; undef_method :load_iseq; end
  load "#{d}/b.rb"
  p bb
end
p I.compile("x = 5; [1,2].each { |y; z| p x + y }").eval
p I.compile("END { p :end }; BEGIN { p :begin }").eval
i = I.compile("case ARGV.size; when 0, 1.0 then :a; when 'x', :b, nil then 2 else 3 end")
p i.eval, i.to_a.last
b = i.to_binary
p I.load_from_binary(b).to_a == i.to_a, b.encoding, I.load_from_binary_extra_data(b)
bin = I.compile("[1, 2.5, 3r, 2i, 10**30, 100000000000000000000000, /a#{1}b/, /x/i, :é, 'é', 1..2, {a: 1, 'b' => [1, nil]}, %w[a b], Object, (1 if $a..$b)]; def q(a, *b, k: {x: 1}, **o, &c) = [a, b, k, o]; q(1, 2, k: 3, z: 4) { }").to_binary
p I.load_from_binary(bin).eval
m = I.compile("def w(a) = a.map { |x| x * 2 }\n").tap(&:eval).then { I.of(method(:w)) }
p m.to_a[5], I.load_from_binary(m.to_binary).to_a == m.to_a
I.compile_option = { frozen_string_literal: true }
p I.compile_option[:frozen_string_literal], I.compile("'a'.frozen?").eval, eval("'a'.frozen?")
I.compile_option = nil
i = I.compile("1 + 2")
p i, i.eval, i.path, i.absolute_path, i.label, i.base_label, i.first_lineno
puts i.disasm
p i.to_a.tap { |a| a[4].delete(:node_id); a[4].delete(:node_ids) }
p I.compile("().foo", nil, nil, 0, false).to_a.last
i = I.compile("def a(x, y = 1, *z, k: 2, &b) = [x, y, z, k, b, __FILE__, __dir__, @a]\np a(4)\n", "foo.rb", "/x/foo.rb", 7)
i.eval
p i.absolute_path
puts i.disasm
b = i.to_binary("extra")
j = I.load_from_binary(b)
j.eval
p I.of(method(:a)), I.of(method(:a)).equal?(I.of(method(:a)))
puts I.of(method(:a)).disasm
begin; I.compile("1 +"); rescue SyntaxError => e; p e.class; end
i.each_child { |c| p c; p c.trace_points }
begin; I.of(method(:a)).eval; rescue TypeError => e; p e.message; end
begin; I.of(method(:a)).to_binary; rescue => e; p e; end
require "forwardable"
class Pair
  extend Forwardable
  def_delegators :@list, :size, :<<, :first
  def_delegator "self.class", :name, :kind
  def initialize = @list = []
end
pair = Pair.new
pair << 1 << 2
p pair.size, pair.first, pair.kind
