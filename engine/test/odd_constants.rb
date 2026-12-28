# Constants whose names are in other encodings.
names = ["\u{de}", "\u{c0}"].map { |c| c.encode("iso-8859-15") } + ["\u{391}", "\u{ff21}"].flat_map { |c| [c.encode("cp932"), c.encode("euc-jp")] } + ["\u{1c4}", "\u{1f2}"]
names.each do |n|
  m = Module.new
  p m.const_defined?(n), (m.const_get(n) rescue $!.class), eval("defined?(m::#{n})")
  m.const_set(n, 42)
  p m.const_get(n), eval("defined?(m::#{n})"), eval("m::#{n}"), m.constants == [n.to_sym]
  m.__send__(:remove_const, n)
  p m.const_defined?(n), m.module_eval("class #{n}; self; end") == m.const_get(n)
end
m = Module.new
m.const_set("V\u{3c0}".b, 1)
m.const_set("V\u{3c0}".encode("euc-jp"), 2)
p m.constants, m.constants.map(&:encoding), m.constants.map { |c| m.const_get(c) }
p((m.const_set("\u{391}".b, 1) rescue $!.class))
%w[utf-16be utf-16le utf-32le].each { |e| Module.new.const_set("X\u{3042}".encode(e), 1) rescue p $!.class }
["\u{fe}", "\u{e0}"].map { |c| c.encode("iso-8859-15") }.push("\u{3b1}".encode("cp932"), "\u{3042}".encode("euc-jp")).each { |n| Module.new.const_set(n, 1) rescue p $!.class }
