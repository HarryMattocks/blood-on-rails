# An array yielded with keywords that come to nothing: blocks of plain parameters spread it, others do not.
K = {}.freeze
def a(*v) = yield(*v, **K)
def b(*v) = (h = {}; yield(*v, **h))
def m(*v, **k) = [v, k]
def c(*v) = m(*v, **K)
def d(*v, &b) = b.call(*v, **K)
def e(v) = yield(v, **K)
def f(*v) = yield(*v, **{ z: 1 })
p a([1, 2]) { |k, v| [k, v] }, b([1, 2]) { |k, v| [k, v] }, c([1, 2]), d([1, 2]) { |k, v| [k, v] }, e([1, 2]) { |k, v| [k, v] }
p a([1, 2]) { |k| k }, a([1, 2]) { |*k| k }, a([1, 2]) { |k, *v| [k, v] }, a([1, 2]) { |k, v = 3| [k, v] }, a([1, 2], 3) { |k, v| [k, v] }, a { |k, v| [k, v] }
p a([1, 2]) { |k, v, z: 0| [k, v, z] }, f([1, 2]) { |k, v| [k, v] }, f([1, 2]) { |k, v, z: 0| [k, v, z] }, a([1, 2]) { |k, **o| [k, o] }, f([1, 2]) { |k, v, **o| [k, v, o] }
p a([1, 2]) { |k, | k }, a([1, 2]) { |k, (v, w)| [k, v, w] }, a([1, 2]) { |k, v, &b| [k, v, b] }, a([[1, 2]]) { |(k, v), w| [k, v, w] }
def g(list) = yield(*list)
p g([[1, 2], Hash.ruby2_keywords_hash({})]) { |k, v, **nil| [k, v] }, a([1, 2]) { |k, v, **nil| [k, v] }
require "pp"
pp({ key: 42, "s" => [1, { a: nil }] })
