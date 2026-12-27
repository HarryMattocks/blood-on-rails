require "google/protobuf"
require "google/protobuf/descriptor_pb"
def t(name) = begin; puts("#{name}: #{yield.inspect}"); rescue Exception => x; puts "#{name}: #{x.class}: #{x.message.gsub(/0x\h+/, "0x")}"; end
D = Google::Protobuf
F = D::FieldDescriptorProto
f = ->(n, i, ty, label = :LABEL_OPTIONAL, **o) { F.new(name: n, number: i, type: ty, label: label, **o) }
file = D::FileDescriptorProto.new(name: "t.proto", package: "t", syntax: "proto3",
  enum_type: [D::EnumDescriptorProto.new(name: "Color", value: [D::EnumValueDescriptorProto.new(name: "RED", number: 0), D::EnumValueDescriptorProto.new(name: "BLUE", number: 5)])],
  message_type: [D::DescriptorProto.new(name: "M", field: [f.("i", 1, :TYPE_INT32), f.("s", 2, :TYPE_STRING), f.("b", 3, :TYPE_BYTES), f.("d", 4, :TYPE_DOUBLE), f.("u", 5, :TYPE_UINT64), f.("l", 6, :TYPE_INT32, :LABEL_REPEATED),
    f.("kid", 7, :TYPE_MESSAGE, type_name: ".t.M"), f.("c", 8, :TYPE_ENUM, type_name: ".t.Color"), f.("m", 9, :TYPE_MESSAGE, :LABEL_REPEATED, type_name: ".t.M.ME"), f.("one", 10, :TYPE_INT32, oneof_index: 0), f.("two", 11, :TYPE_STRING, oneof_index: 0), f.("z", 12, :TYPE_BOOL)],
    oneof_decl: [D::OneofDescriptorProto.new(name: "pick")],
    nested_type: [D::DescriptorProto.new(name: "ME", field: [f.("key", 1, :TYPE_STRING), f.("value", 2, :TYPE_INT64)], options: D::MessageOptions.new(map_entry: true))])])
D::DescriptorPool.generated_pool.add_serialized_file(D::FileDescriptorProto.encode(file))
M = D::DescriptorPool.generated_pool.lookup("t.M").msgclass
m = M.new(i: -5, s: "é", b: "\0\xFF".b, d: 1.5, u: 2**64 - 1, l: [1, 2, 300], kid: M.new(s: "k"), c: :BLUE, m: { "a" => 1, "b" => -2 }, two: "t", z: true)
t("fields") { [m.i, m.s, m.s.encoding, m.b, m.b.encoding, m.d, m.u, m.l.to_a, m.kid.s, m.c, m.m.to_h.sort, m.pick, m.one, m.two, m.z] }
t("round trip") { M.decode(M.encode(m)) == m }
t("bytes") { M.encode(M.new(i: 150, s: "testing", l: [3, 270])).unpack1("H*") }
t("json") { [M.encode_json(M.new(i: 1, s: "x", b: "ab", c: :BLUE, u: 5)), M.decode_json('{"i": 7, "l": [1,2], "kid": {"z": true}}').to_h] }
t("bad json") { M.decode_json('{"nope": 1}') }
t("bad bytes") { M.decode("\xFF\xFF".b) }
t("range") { M.new(i: 2**40) }
t("type") { M.new(s: 5) }
t("no field") { M.new(nope: 1) }
t("bad utf8") { M.encode(M.new(s: "\xFF")) }
t("repeated") { l = m.l; l << 4; l.concat([5]); l[0] = 9; [l.to_a, l.size, l.map { |x| x + 1 }, l == [9, 2, 300, 4, 5], (l + [1]).to_a, m.l.first(2)] }
t("map") { x = m.m; x["c"] = 3; x.delete("a"); [x.to_h.sort, x.size, x.has_key?("b"), x["nope"], x.keys.sort] }
t("dup") { a = m.dup; a.s = "other"; d = D.deep_copy(m); d.kid.s = "deep"; [m.s, m.kid.s, a.s, d.kid.s, m.hash == M.decode(M.encode(m)).hash] }
t("clear") { a = m.dup; a.clear_s; a.kid = nil; [a.s, a.kid, a.has_kid?, a.has_pick?] }
t("inspect") { M.new(i: 1, l: [1], m: { "q" => 1 }).inspect }
t("descriptor") { d = M.descriptor; [d.name, d.map(&:name), d.lookup("c").subtype.name, d.lookup("l").label, d.enum_for(:each_oneof).map(&:name)] }
t("freeze") { a = M.new(l: [1]); a.freeze; a.i = 3 }
t("enum") { [M.new(c: 5).c, M.new(c: 77).c, M.new(c: :NOPE)] }
t("many") { 500.times.map { |i| M.decode(M.encode(M.new(i: i, kid: M.new(l: [i] * 3)))) }.sum { |x| x.i + x.kid.l.sum } }
GC.start
t("still") { m.kid.s + m.l.to_a.inspect }
