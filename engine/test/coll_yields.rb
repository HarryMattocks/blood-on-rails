# What each Enumerable method hands to blocks, lambdas and methods.
def p(*list) = puts(list.map { |x| x.inspect.gsub(/0x\h+/, "0x") })

def z(a, b) = (p [a, b]; 1)
def y(a) = (p a; 1)
%i[map each select any? flat_map each_with_index find sort_by group_by partition all? count reject each_entry sum to_h filter_map min_by max_by minmax_by find_all none? one? each_pair collect detect find_index take_while drop_while uniq each_with_object inject zip cycle each_slice each_cons chunk_while slice_when chunk to_set tally delete_if keep_if reject! select! filter! map! sum filter each_key each_value transform_values transform_keys].each do |m|
  [:z, :y].each do |w|
    next if m == :cycle
    args = { each_with_object: [0], each_slice: [1], each_cons: [1] }[m] || []
    h = { 1 => 2 }
    r = begin; h.respond_to?(m) ? h.__send__(m, *args, &method(w)) : :none; rescue ArgumentError, TypeError, NoMethodError => e; "#{e.class} #{e.message}"; end
    puts "#{m} #{w} #{Enumerator === r ? 0 : r.inspect.gsub(/0x\h+/, "0x")}"
  end
end
class Y2; include Enumerable; def each = (yield 1, 2; yield 3, 4; self); end
%i[map select any? flat_map each_with_index find sort_by group_by partition all? count reject each_entry sum filter_map min_by max_by minmax_by none? one? find_index take_while drop_while uniq inject].each do |m|
  [:z, :y].each do |w|
    r = begin; Y2.new.__send__(m, &method(w)); rescue ArgumentError, TypeError, NoMethodError => e; "#{e.class} #{e.message}"; end
    puts "#{m} #{w} #{r.inspect.gsub(/0x\h+/, "0x")[0, 40]}"
  end
  r = begin; Y2.new.__send__(m) { |a| p a; 1 }; rescue ArgumentError, TypeError, NoMethodError => e; "#{e.class} #{e.message}"; end
  puts "#{m} #{r.inspect.gsub(/0x\h+/, "0x")[0, 40]}"
  r = begin; Y2.new.__send__(m) { |a, b| p [a, b]; 1 }; rescue ArgumentError, TypeError, NoMethodError => e; "#{e.class} #{e.message}"; end
  puts "#{m} #{r.inspect.gsub(/0x\h+/, "0x")[0, 40]}"
end
class Ar; include Enumerable; def each(&b) = (p b.arity; b.call(1); self); end
Ar.new.map { |a, b| }; Ar.new.map { |a| }; Ar.new.map(&:to_s)
def g(e) = (r = e.grep(/(b)/) { $1 }; [r, $~ && $~[0]])
class En; include Enumerable; def each = (yield "abc"; yield "zbz"; self); end
class E3; include Enumerable; def each = (yield "abc"; "q" =~ /q/; yield "zbz"; yield "n"; p $~; self); end
p g(["abc", "b"]), g(En.new), g(E3.new)
def h(e) = (e.any?(/b/); $~ && $~[0])
p h(["abc"]), h(En.new)
"z" =~ /z/; p ["b"].grep(/b/), $~[0], ["b", 1, nil, :b].grep_v(/b/), $~[0]
