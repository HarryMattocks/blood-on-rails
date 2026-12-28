# The Prism that comes with Ruby, without RubyGems.
$:.reject! { |d| d.include?("/gems/") }
require "prism"; p Prism::VERSION, $".grep(/prism.*so/).map { |f| f[/prism\/prism.so/] }
r = Prism.parse("def a(b = 1) = b + 2 # hi\nx = [1, *y]"); puts r.value.inspect; p r.comments.map(&:location).map(&:slice), Prism.lex("a + 1").value.map { |t, _| t.type }, Prism.parse("1 +").errors.map(&:message), Prism.dump("1").size, Prism.parse_file(__FILE__).success?, (require "prism/prism" rescue $!), (begin; require "prism/none"; rescue LoadError; $!.message; end)
