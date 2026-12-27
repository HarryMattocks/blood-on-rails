# Random doubles as text and back, in the formats that use Ruby's own C code. Run it on the engine and on CRuby and
# compare what they print. See spec/floats.sh.
x = ENV["SEED"].to_i * 7_919 + 12_345
n = ENV["COUNT"].to_i
rand64 = lambda do
  # xorshift64*, so that both sides see the same numbers.
  x ^= x >> 12
  x ^= (x << 25) & 0xffffffffffffffff
  x ^= x >> 27
  (x * 2685821657736338717) & 0xffffffffffffffff
end
formats = %w[%e %.0e %.17g %g %#g %.3g %f %.2f %.20f %.0f %a %.3a %G %E %A %+.1f %012.4f %-14.3e| %.30e %#.0f]
n.times do |i|
  bits = rand64.()
  if i.even?
    # Any bit pattern that is a finite number.
    exp = (bits >> 52) & 2047
    exp = 2046 if exp == 2047
    frac = format("%013x", bits & 0xfffffffffffff)
    text = "#{"-" if bits[63] == 1}0x#{exp == 0 ? 0 : 1}.#{frac}p#{exp == 0 ? -1022 : exp - 1023}"
  else
    # A decimal as people write them, now and then with a big exponent.
    digits = (bits % 10**(1 + (bits >> 40) % 19)).to_s
    at = (bits >> 50) % (digits.size + 1)
    text = "#{"-" if bits[60] == 1}#{at == 0 ? "0" : digits[0, at]}.#{digits[at, 99].then { |d| d.empty? ? "0" : d }}"
    text += "e#{(bits >> 33) % 620 - 310}" if bits[59] == 1
  end
  f = Float(text)
  next unless f.finite?
  s = f.to_s
  puts "#{text} #{s} #{Float(s) == f} #{text.to_f == f} #{format(formats[i % 20], f)} #{format(formats[(i / 2) % 20], f)} #{format("%a", f)} #{format("%.17g", f)}"
end
