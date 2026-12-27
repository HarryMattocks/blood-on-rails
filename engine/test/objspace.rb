require "objspace"
o = nil
q = nil
ObjectSpace.trace_object_allocations do
  o = Object.new
end
i = %i[sourcefile sourceline class_path method_id].map { |m| ObjectSpace.send("allocation_#{m}", o) }
p i
ObjectSpace.trace_object_allocations do
  o = Object.new
  q = "a" + "b"
  1
end
p %i[sourcefile sourceline class_path method_id].map { |m| ObjectSpace.send("allocation_#{m}", o) }
def mk = "x#{1}y"
ObjectSpace.trace_object_allocations { q = mk; o = [1].map { |x| [x] } }
p %i[sourcefile sourceline class_path method_id].map { |m| ObjectSpace.send("allocation_#{m}", q) }
p %i[sourcefile sourceline class_path method_id].map { |m| [ObjectSpace.send("allocation_#{m}", o), ObjectSpace.send("allocation_#{m}", o[0])] }
read = ->(line) { eval(line.gsub('":', '"=>').gsub("#", "\\\\#")) }
plain = ->(object) { read[ObjectSpace.dump(object)].slice("type", "value", "length", "size", "frozen", "encoding", "coderange", "name", "struct", "ivars", "fd") }
["abc", "é\n", "a\"\\\t\x01", [1, "x"], { a: 1 }, Object.new, String, Kernel, 1..2, proc { }, $stdout, Thread.current, /a/, 2**70, Mutex.new].each { |x| p plain[x] }
[nil, true, 12, :"a\"b", 1.5].each { |x| puts ObjectSpace.dump(x) }
p ObjectSpace.reachable_objects_from([1, "a", :b, Object]), ObjectSpace.reachable_objects_from({ "a" => "b" }), ObjectSpace.reachable_objects_from(1)
keep = ["findme-#{1}"]
all = ObjectSpace.dump_all(output: :string).lines
found = all.find { |x| x.include?('"value":"findme-1"') }
at = found[/"address":("0x\h+")/, 1]
p found[/"type":"(\w+)"/, 1], all.any? { |x| x[/"references":.*/]&.include?(at) }, all[0].include?('"ROOT"'), all.all? { |x| x.start_with?("{") && x.end_with?("}\n") }
p ObjectSpace.memsize_of(1), ObjectSpace.memsize_of("a"), (ObjectSpace.dump(1, output: 3) rescue $!), ObjectSpace.internal_class_of("a")
p ObjectSpace.count_objects_size({ T_STRING: 5 }).values.all?(Integer), (ObjectSpace.count_nodes(3) rescue $!)
ObjectSpace.trace_object_allocations_start
from = GC.count
made = "new" + "one"
since = ObjectSpace.dump_all(output: :string, since: from).lines
ObjectSpace.trace_object_allocations_stop
one = read[since.find { |x| x.include?('"value":"newone"') }]
p one.slice("line", "method"), File.basename(one["file"])
