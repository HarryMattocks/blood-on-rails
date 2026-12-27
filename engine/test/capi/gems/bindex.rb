require "skiptrace"
def t(name) = begin; puts("#{name}: #{yield.inspect}"); rescue Exception => x; puts "#{name}: #{x.class}: #{x.message}"; end
class K
  def outer(a) = [1].each { |x| inner(a + x) }
  def inner(b)
    c = b * 2
    $b = Skiptrace.current_bindings
    raise "x"
  end
end
o = K.new
begin; o.outer(5); rescue => e; $e = e; end
b = $b.reject { |x| x.nil? }
t("locals") { b.first(3).map { |x| x.local_variables.first(3).map { |v| [v, v == :o ? 0 : x.local_variable_get(v)] } } }
t("self") { b.first(3).map { |x| x.receiver.class } }
t("eval") { [b[0].eval("c + 1"), b[1].eval("x"), b[0].eval("__method__")] }
t("lines") { b.first(3).map { |x| x.source_location[1] } }
t("error") { $e.bindings.first.local_variable_get(:c) rescue $!.class }
