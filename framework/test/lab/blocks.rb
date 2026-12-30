# Blocks: yield, &block, next, break, return, lambdas, and the methods that take them.
module Lab
  ADD = ->(a, b) { a + b }
  STEPS = [->(n) { n + 1 }, ->(n) { n * 3 }].freeze
  NAMES = %w[ann bob cy dee].freeze

  def self.twice = (yield; yield)
  def self.with(v) = yield(v)
  def self.pair = yield(1, 2)
  def self.pass(&block) = with(5, &block)
  def self.pass_on(&) = with(7, &)
  def self.maybe = block_given? ? yield : "none"
  def self.each_name(&block) = NAMES.each(&block)
  def self.first_long(min)
    NAMES.each { |n| return n if n.size >= min }
    nil
  end
  def self.guard(n)
    return "neg" if n < 0
    return "zero" if n.zero?
    "pos"
  end
  def self.wrap
    before = "<"
    r = yield
    "#{before}#{r}>"
  end
  def self.around(log)
    log << "in"
    yield
    log << "out"
    log
  end
  def self.safe
    n = 1
    yield + n
  ensure
    n = 0
  end
  def self.count_to(n)
    i = 0
    while i < n
      yield i
      i += 1
    end
    i
  end
  def self.kw(a, b = 2, *rest, c:, d: 4, **more) = "#{a} #{b} #{rest.size} #{c} #{d} #{more.size}"
  def self.splat(*xs) = xs.sum
  def self.opts(**o) = o[:a].to_s + o.size.to_s
  def self.fact(n) = n <= 1 ? 1 : n * fact(n - 1)

  def self.case_0 = (n = 0; twice { n += 1 }; n)
  def self.case_1 = with(3) { |v| v * 2 }
  def self.case_2 = pair { |a, b| a + b }
  def self.case_3 = pass { |v| v + 1 }
  def self.case_4 = pass_on { _1 * 2 }
  def self.case_5 = maybe
  def self.case_6 = maybe { "some" }
  def self.case_7 = (s = +""; out = []; each_name { |n| out << n.upcase }; out.join(","))
  def self.case_8 = first_long(3)
  def self.case_9 = first_long(9)
  def self.case_10 = guard(-1) + guard(0) + guard(5)
  def self.case_11 = wrap { "x" }
  def self.case_12 = around([]) { 1 }.join("-")
  def self.case_13 = [1, 2, 3, 4].map { |v| next 0 if v.even?; v }.sum
  def self.case_14 = [1, 2, 3, 4].each { |v| break v * 10 if v > 2 }
  def self.case_15 = [1, 2, 3].each { |v| v }.size
  def self.case_16 = [3, 4, 5].each_with_index.map { |v, i| v * i }.sum
  def self.case_17 = [[1, 2], [3, 4]].map { |a, b| a * b }.sum
  def self.case_18 = [[1, [2, 3]], [4, [5, 6]]].map { |a, (b, c)| a + b + c }.join(",")
  def self.case_19 = [1, 2, 3].map { _1 * 2 }.join
  def self.case_20 = [1, 2, 3].select { _1 > 1 }.map { _1 * _1 }.sum
  def self.case_21 = ADD.call(2, 3)
  def self.case_22 = STEPS.reduce(2) { |acc, f| f.call(acc) }
  def self.case_23 = (f = ->(x) { x + 1 }; g = ->(x) { x * 2 }; g.(f.(3)))
  def self.case_24 = (f = lambda { |x| return x * 2; 0 }; f.call(4))
  def self.case_25 = (f = proc { |x| x.to_s }; f.call(7))
  def self.case_26 = 5.then { _1 + 1 }
  def self.case_27 = "abc".then { |s| s.upcase }
  def self.case_28 = [3, 1, 2].tap { |a| a.push(9) }.size
  def self.case_29 = "b".in?(%w[a b c])
  def self.case_30 = "z".presence_in(%w[a b c])
  def self.case_31 = "a".presence_in(%w[a b c])
  def self.case_32 = (x = nil; x&.then { 1 })
  def self.case_33 = (x = "v"; x&.then { |s| s + "!" })
  def self.case_34 = count_to(3) { |i| i }
  def self.case_35 = (t = 0; count_to(4) { |i| t += i }; t)
  def self.case_36 = (t = 0; 3.times { |i| t += i }; t)
  def self.case_37 = (t = 0; 1.upto(4) { |i| t += i }; t)
  def self.case_38 = (i = 0; loop { i += 1; break if i > 4 }; i)
  def self.case_39 = (i = 10; i -= 3 until i < 0; i)
  def self.case_40 = (r = []; [1, 2, 3].each { |v| next if v == 2; r << v }; r.join)
  def self.case_41 = (r = [1, 2, 3, 4].each_with_object([]) { |v, acc| acc << v * 2 if v.odd? }; r.join(","))
  def self.case_42 = [1, 2, 3].inject { |a, b| a * b }
  def self.case_43 = [1, 2, 3].reduce(10) { |a, b| a - b }
  def self.case_44 = kw(1, c: 3)
  def self.case_45 = kw(1, 9, 8, 7, c: 3, d: 5, e: 6)
  def self.case_46 = splat(1, 2, 3)
  def self.case_47 = splat
  def self.case_48 = (xs = [4, 5]; splat(1, *xs))
  def self.case_49 = opts(a: 1, b: 2)
  def self.case_50 = (h = { a: 5 }; opts(**h, z: 1))
  def self.case_51 = fact(6)
  def self.case_52 = [1, 2, 3].find { |v| v > 5 } || "none"
  def self.case_53 = (found = nil; [1, 2, 3].each { |v| (found = v; break) if v == 2 }; found)
  def self.case_54 = [[1, 2], [3, 4]].each_with_index.map { |(a, b), i| a + b + i }.sum
  def self.case_55 = (a, b = 1, 2; a, b = b, a; "#{a}#{b}")
  def self.case_56 = (a, *b = 1, 2, 3; "#{a}:#{b.size}")
  def self.case_57 = (a, (b, c) = 1, [2, 3]; a + b + c)
  def self.case_58 = (first, *, last = [1, 2, 3, 4]; first + last)
  def self.case_59 = safe { 4 }
  def self.case_60 = (v = [1, 2, 3].each_slice(2).to_a.size rescue 0; v)
  def self.case_61 = NAMES.each_with_index.select { |_, i| i.even? }.map(&:first).join
  def self.case_62 = NAMES.map.with_index(1) { |n, i| "#{i}#{n}" }.join(" ")
  def self.case_63 = (seen = []; NAMES.each_with_index { |n, i| seen << "#{i}=#{n}" }; seen.last)
  def self.case_64 = NAMES.filter_map { |n| n.upcase if n.size == 3 }.join
  def self.case_65 = NAMES.partition { _1.size == 3 }.map(&:size).join("/")
end
