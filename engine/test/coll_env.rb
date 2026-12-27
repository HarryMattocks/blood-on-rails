# ENV, and what nil, true, Array() and Hash() answer.

ENV["BOR_T"] = "1"; p ENV["BOR_T"], ENV.fetch("BOR_T")
p ENV.key?("BOR_T"), ENV.key("1").nil?, ENV.delete("BOR_T"), ENV["BOR_T"], ENV.delete("NOPE_X") { |k| k * 2 }
[-> { ENV.fetch("NOPE_X") }, -> { ENV["a\0b"] }, -> { ENV["a=b"] = "1" }, -> { ENV[""] = "1" }, -> { ENV[1] }, -> { ENV["a"] = 1 }, -> { ENV.freeze }, -> { ENV.dup }, -> { ENV.clone(freeze: 1) }].each { |l| begin; p l.call; rescue => e; p e.class, e.message; end }
ENV.replace("A" => "x", "B" => "y")
p ENV, ENV.to_s, ENV.to_a, ENV.map { |k, v| k + v }, ENV.select { |k, v| v == "y" }, ENV.shift, ENV.size, ENV.each_pair.size, ENV.class, ENV.update("B" => "z") { |k, a, b| a + b }, ENV.values_at("A", "B"), ENV["B"].frozen?, ENV["B"].encoding
p nil.to_s.equal?(nil.to_s), nil & 1, nil.to_a, nil.rationalize, nil.to_c, nil === nil, true ^ true, true.to_s.frozen?, nil.to_s.encoding
class O; def initialize(x) = @x = x; def to_a = @x; end
p Array(O.new([1])), Array(O.new(nil)).size, Array(nil), Array(1..3), Array({ a: 1 }), Array("a"), Hash([]), Hash(nil), Hash([[1, 2]].to_h)
[-> { Array(O.new(3)) }, -> { Hash([1]) }, -> { Hash(1) }].each { |l| begin; p l.call; rescue => e; p e.class, e.message; end }
