# What built-ins read in C works in every ractor.
Warning[:experimental] = false
def t(n) = p([n, yield]) rescue p([n, ($!.cause || $!).class, ($!.cause || $!).message])
t(:split) { Ractor.new { ["a b".split, "a,b".split(","), "a b c".split(nil, 2), "ab".split(/b/)] }.take }
t(:join) { Ractor.new { [[1, 2].join, [1, [2]].join("-"), [1].join(nil)] }.take }
t(:text) { Ractor.new { ["a\n".chomp, "a\nb".lines, %w[a b].join.to_sym, "a\nb".each_line(chomp: true).to_a, %w[a b].inspect, [1, [2]].to_s] }.take }
t(:puts) { Ractor.new { $stdout.puts 1, [2, [3]]; $stdout.print "a", "b\n"; p 5 }.take }
t(:semi) { Ractor.new { $; }.take }
t(:comma) { Ractor.new { $, }.take }
