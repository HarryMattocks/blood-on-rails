# A bit of everything together.

a = (1..40).map { |i| [i, "s#{i}", { i => i.to_s }] }
p a.flatten(1).size, a.sort_by { |x| -x[0] }.first, a.map(&:last).reduce({}) { |m, h| m.merge(h) }.size
h = Hash.new { |hh, k| hh[k] = [k] * 3 }
30.times { |i| h["k#{i % 7}"] << "v#{i}" }
p h, h.to_a.transpose.size, h.invert.size, h.group_by { |k, v| v.size }
p (1..Float::INFINITY).lazy.map { |x| x * 2 }.select { |x| x % 3 == 0 }.zip(4..9).first(3)
e = [1, 2, 3].each
p e.next, e.peek, e.next, e.next, (e.next rescue $!.message)
p (1..10).each_slice(3).with_index.map { |s, i| [s, i] }, ("a".."c").to_a rescue p $!.message
p a.product([1, 2]).size, a.combination(2).count, [3, 1, 2].sort.join("-"), [1, [2, [3]]].flatten
p [0.1] * 3, [0.1, 0.2, 0.3].sum, h.hash == h.dup.hash, a.uniq.size, (a | a).size, a.pack("") rescue p $!.class
