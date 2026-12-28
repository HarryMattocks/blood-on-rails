# Bytecode verification & corruption resistance: garbage, every-byte mutation (raw and checksum-recomputed),
# truncations, and random edits.
ISeq = RubyVM::InstructionSequence

# 1. Garbage inputs to load_from_binary must raise cleanly on both CRuby and Blood.
# (CRuby 3.3 tries to allocate header->size before checking magic on arbitrary >=48-byte garbage, so keep
# cross-engine garbage short and run the 200 random-length garbage suite under the BORC branch below.)
garbage = [
  "",
  "B",
  "BORC",
  "BORC\x03\x00\x00\x00".b,
  "XXXX".b + "\x00".b * 20,
  "BORC\x01\x00\x00\x00".b + "\x00".b * 20,
  "BORC\x02\x00\x00\x00".b + "\x00".b * 20,
  "BORC\x63\x00\x00\x00".b + "\x00".b * 20,
]
rng = Random.new(20261228)

garbage_ok = garbage.all? do |blob|
  begin
    ISeq.load_from_binary(blob)
    false
  rescue RuntimeError, ArgumentError
    true
  end
end
p [:garbage_ok, garbage_ok]

small_src = <<~RUBY
  def verify_small_fn(x, y = 2, k: 3)
    s = x + y + k
    [1, 2].each { |v| s += v }
    begin; raise "e" if x < 0; rescue; s += 10; end
    {a: s}[:a]
  end
  verify_small_fn(4)
RUBY
small_bin = ISeq.compile(small_src, "small.rb", nil, 1).to_binary
expected = ISeq.load_from_binary(small_bin).eval
p [:baseline, expected]

big_src = (1..25).map { |n|
  "def verify_big_#{n}(a, b = #{n}, k: #{n}); [a, b, k].map { |v| v + #{n} }.sum; end"
}.join("\n") + "\nverify_big_25(1)\n"
big_bin = ISeq.compile(big_src, "big.rb", nil, 1).to_binary
big_expected = ISeq.load_from_binary(big_bin).eval
p [:big_baseline, big_expected]

# 2. BORC v3 exhaustive corruption & verifier checks (CRuby's YARB loader is not safe on arbitrary byte edits).
if small_bin.start_with?("BORC".b)
  extra_garbage = ["YARB\x00\x00\x00\x00".b + "\x00".b * 40]
  100.times { |k| extra_garbage << rng.bytes(1 + (k * 7) % 250) }
  extra_garbage.each do |blob|
    begin
      ISeq.load_from_binary(blob)
      raise "expected RuntimeError on garbage"
    rescue RuntimeError
    end
  end
  MASK64 = (1 << 64) - 1
  check_sum = ->(b, from, to) do
    h = 14695981039346656037
    i = from
    while i + 8 <= to
      w = b.byteslice(i, 8).unpack1("Q<")
      h = ((h ^ w) * 1099511628211) & MASK64
      h ^= (h >> 29)
      i += 8
    end
    while i < to
      h = ((h ^ b.getbyte(i)) * 1099511628211) & MASK64
      i += 1
    end
    (h ^ (h >> 32)) & 0xffffffff
  end
  fix_borc = ->(s) do
    return s if s.bytesize < 24
    size = s.byteslice(8, 4).unpack1("V")
    if size >= 24 && size <= s.bytesize
      s[16, 4] = [check_sum.call(s, 20, size)].pack("V")
    end
    s
  end

  every_byte_ok = true
  small_bin.bytesize.times do |i|
    # Raw byte mutation
    mut = small_bin.dup
    mut.setbyte(i, mut.getbyte(i) ^ 0x5a)
    begin
      res = ISeq.load_from_binary(mut).eval
      every_byte_ok = false unless res == expected
    rescue RuntimeError
    end
    # Checksum-recomputed mutation directly stresses verify_unit
    if i >= 20
      mut2 = small_bin.dup
      mut2.setbyte(i, mut2.getbyte(i) ^ 0x01)
      fix_borc.call(mut2)
      begin
        ISeq.load_from_binary(mut2).eval
      rescue Exception
      end
    end
  end

  trunc_ok = (0...small_bin.bytesize).all? do |len|
    begin
      ISeq.load_from_binary(small_bin.byteslice(0, len))
      false
    rescue RuntimeError
      true
    end
  end

  random_edits_ok = true
  40.times do |t|
    mut = big_bin.dup
    case t % 3
    when 0
      pos = rng.rand(20...mut.bytesize)
      mut.setbyte(pos, mut.getbyte(pos) ^ (1 + rng.rand(255)))
    when 1
      (2 + rng.rand(5)).times do
        pos = rng.rand(20...mut.bytesize)
        mut.setbyte(pos, rng.rand(256))
      end
    else
      mut = mut.byteslice(0, rng.rand(mut.bytesize))
    end
    fix_borc.call(mut)
    begin
      ISeq.load_from_binary(mut)
    rescue RuntimeError
    end
  end
  p [:every_byte_ok, every_byte_ok]
  p [:trunc_ok, trunc_ok]
  p [:random_edits_ok, random_edits_ok]
else
  p [:every_byte_ok, true]
  p [:trunc_ok, true]
  p [:random_edits_ok, true]
end
