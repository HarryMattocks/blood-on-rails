# Integer, Float, Rational, Complex and Math at the edges.
def t
  r = begin
    yield.inspect
  rescue Exception => e
    "#{e.class}: #{e.message}"
  end
  puts r
end

t { 5 % 0.0 }
t { 5.0 % 0.0 }
t { 5.divmod(0.0) }
t { 5.div(0.0) }
t { (2**70).div(0.0) }
t { (2**70) % 0.0 }
t { (2**70).divmod(0.0) }
t { 5.0.divmod(0) }
t { 1 << (2**63) }
t { 1 << (2**64) }
t { 1 << (2**70) }
t { 0 << (2**70) }
t { -1 >> (2**70) }
t { 1 << nil }
t { 1 << "a" }
t { 1 << 1.9 }
t { 1 & 1.5 }
t { 1 & nil }
t { (2**70) & 1.5 }
t { (2**70) & nil }
t { 1 & "a" }
t { 1 + :a }
t { 1 + "a" }
t { 1 + nil }
t { 1 < nil }
t { 1 < :a }
t { 1 < "a" }
t { 1.5 < "a" }
t { 25.round(-1, half: "foo") }
t { 25.round(-1, half: :foo) }
t { 25.round(-1, half: 1) }
t { 25.round(half: "foo") }
t { 2.5.round(half: "DOWN") }
t { 2.5.round(half: nil) }
t { 25.round(-1, half: :DOWN) }
t { 25.round(2**40) }
t { 25.round(nil) }
t { 25.round("a") }
t { 25.round(1.9) }
t { 2.5.round(nil) }
t { 25.floor(-400) }
t { 25.floor(-40) }
t { -25.floor(-40) }
t { 25.ceil(-40) }
t { 1.fdiv(nil) }
t { 1.fdiv("a") }
t { (2**70).fdiv(nil) }
t { 1.fdiv(3r) }
t { 3.7.remainder(2**70) }
t { 5.remainder(3.5) }
t { 5.remainder("a") }
t { (2**70).remainder("a") }
t { 0 ** -1 }
t { 0 ** -1.0 }
t { 0 ** -(2**70) }
t { 2 ** (2**70) }
t { (2**70) ** (2**70) }
t { 3 ** (2**40) }
t { (-3) ** (2**40+1) }
t { (-8) ** 0.5 }
t { (-8.0) ** (1/3r) }
t { 4 ** 0.5r }
t { 2 ** -(2**40) }
t { 10.pow(3, 0) }
t { 10.pow(3, -7) }
t { 10.pow(-3, 7) }
t { 10.pow(3, 1.0) }
t { 10.pow(3r, 7) }
t { 10.digits(1) }
t { 10.digits(-1) }
t { -10.digits }
t { 10.digits("a") }
t { 10.digits(2**70) }
t { 10.to_s(1) }
t { 10.to_s(37) }
t { 10.to_s(2**40) }
t { 10.bit_length }
t { 1.coerce("2") }
t { 1.coerce(nil) }
t { 1.coerce(1.5) }
t { 1.coerce(:a) }
t { 1.0.coerce("2") }
t { 10[0..3] }
t { 10[1,2] }
t { 10[..3] }
t { 16[..3] }
t { 10[3..1] }
t { 10[1..] }
t { 10[-1] }
t { 10[2**70] }
t { -1[2**70] }
t { 10["a"] }
t { Integer.sqrt(-1) }
t { Integer.sqrt("a") }
t { Integer.sqrt(2**70+1) }
t { Integer.sqrt(24.9) }
t { Integer.try_convert("1") }
t { Integer.try_convert(1.5) }
t { 1.ceildiv(2) }
t { 7.gcd(2.0) }
t { 7.lcm(nil) }
t { 1.upto(nil){} }
t { 1.upto(nil) }
t { 1.upto("a").size }
t { 1.upto(3.5).size }
t { 1.downto(nil){} }
t { 1.0.to_r }
t { 1.eql?(1.0) }
t { 1 == 1r }
t { 1.equal?(1) }
t { 1.size }
t { (2**64).size }
t { (2**65).size }
t { (2**200).size }
t { 1.5.floor(20) }
t { 1.5.next_float }
t { 0.0.next_float }
t { 0.1.rationalize }
t { 3.14.rationalize(0.01) }
t { 0.3.to_r }
t { 1.0.numerator }
t { Float::NAN.numerator }
t { Float::INFINITY.to_i }
t { Float::INFINITY.floor }
t { Float::INFINITY.round }
t { Float::INFINITY.round(2) }
t { Float::INFINITY.round(-2) }
t { 0.5.divmod(0.1) }
t { -0.0.round }
t { -0.4.round }
t { -0.4.round(1) }
t { 1.clone(freeze: false) }
t { 1.5.clone(freeze: false) }
t { 1.dup }
t { Numeric.new <=> 1 }
t { Numeric.new + 1 }
t { Numeric.new.coerce(1) }
t { Numeric.new.coerce(Numeric.new).size }
t { Integer.new }
t { Integer.allocate }
t { 1.step(10, 0) {} }
t { 1.step(10, nil) {} }
t { 1.step(10, "1") }
t { 1.step(10, 0) }
t { 1.step(by: 2, to: 5) }
t { 1.step(by: 2, to: 5).size }
t { 1.step(5, 2) }
t { 1.step(5, 2).class }
t { 1.step("a") }
t { 1.step(by: 1, foo: 2) }
t { 1.step(1, to: 2) }
t { 1.step(1,2, by: 2) }
t { 1.0.step(2.0, 0.5).to_a }
t { 1.step(3, 0.5).to_a }
t { 3r }
t { 2i }
t { 1.5r }
t { 3ri }
t { Rational(6, 4) }
t { Rational(-6, -4) }
t { Rational(1, 0) }
t { Rational("1/3") }
t { Rational("1.") }
t { Rational(".") }
t { Rational(".5") }
t { Rational("1_000.5_0e2") }
t { Rational("1__0") }
t { Rational("1_") }
t { Rational(" 1/3 ") }
t { Rational("1/3x") }
t { Rational("1/3x", exception: false) }
t { Rational("1/0") }
t { Rational("1/0", exception: false) }
t { Rational("1e1000000000000000000000") }
t { Rational("1e-1000000000000000000000") }
t { Rational("1.2/3.4") }
t { Rational("1.2e3/3.4e-2") }
t { Rational("1 /3") }
t { Rational("") }
t { Rational("a") }
t { Rational("0x10") }
t { Rational(nil) }
t { Rational(nil, exception: false) }
t { Rational(1, nil) }
t { Rational(:a) }
t { Rational(:a, 1) }
t { Rational(1, :a) }
t { Rational(Object.new, exception: false) }
t { Rational(1.5) }
t { Rational(1.5, 2) }
t { Rational(1, 2.5) }
t { Rational("1.5", "2.5") }
t { Rational(1, 2, exception: 3) }
t { Rational(Complex(1, 0), 2) }
t { Rational(Complex(1, 2), 2) }
t { Rational(Complex(1, 2)) }
t { Rational(Float::NAN) }
t { Rational(Float::INFINITY) }
t { Rational(1r, 1) }
t { Rational(1r, 3r) }
t { Rational(true) }
t { Rational("1", 0) }
t { "1/3".to_r }
t { "abc".to_r }
t { "1.2.3".to_r }
t { "-1.5e3 foo".to_r }
t { "3/".to_r }
t { "3/0".to_r }
t { "1_2_3/4_5".to_r }
t { "1__2".to_r }
t { "+7".to_r }
t { "- 7".to_r }
t { "1e".to_r }
t { "1ex".to_r }
t { "1e2e3".to_r }
t { ".5".to_r }
t { "5.".to_r }
t { "0_8".to_r }
t { "00.00_1".to_r }
t { nil.to_r }
t { 1r/3 + 1r/6 }
t { 1r/3 - 1r/3 }
t { (1r/3) * 3 }
t { (1r/3) * 0.5 }
t { (1r/3) / 0 }
t { (1r/3) / 0.0 }
t { (1r/3) / (-2r/3) }
t { (1r/3).quo(2) }
t { (1r/3).fdiv(2) }
t { (1r/3).fdiv(0) }
t { (1r/3) ** 2 }
t { (1r/3) ** -2 }
t { (-1r/3) ** -3 }
t { (1r/3) ** 0 }
t { (1r/3) ** 0.5 }
t { (1r/3) ** (1r/2) }
t { (1r) ** (2**70) }
t { (-1r) ** (2**70) }
t { (0r) ** -1 }
t { (0r) ** 2 }
t { (3r) ** (2**70) }
t { (1r/3) ** 10000000000 }
t { 2 ** (1r/2) }
t { 2 ** (-3r) }
t { 2 ** -2 }
t { 0 ** -1 }
t { (1r/3) <=> 1 }
t { (1r/3) <=> 0.33 }
t { (1r/3) <=> "a" }
t { (1r/3) == 1 }
t { (1r/3) < nil }
t { (1r/3) + nil }
t { (1r/3) + "a" }
t { (1r/3) * :a }
t { 1 + 1r/3 }
t { 1.5 + 1r/3 }
t { 1 <=> 1r/3 }
t { 1.0 == 1r }
t { (1r/3).coerce(1) }
t { (1r/3).coerce(1.0) }
t { (1r/3).coerce(1i) }
t { (1r/3).coerce(Complex(1,0)) }
t { (1r/3).coerce(Complex(1.5,0)) }
t { (7r/2).round }
t { (5r/2).round }
t { (5r/2).round(half: :even) }
t { (5r/2).round(half: :down) }
t { (5r/2).round(half: "x") }
t { (-5r/2).round }
t { (-7r/2).floor }
t { (-7r/2).ceil }
t { (-7r/2).truncate }
t { (-7r/2).to_i }
t { (1r/3).round(2) }
t { (1r/3).round(-2) }
t { (12345r/7).round(-2) }
t { (12345r/7).floor(1) }
t { (12345r/7).ceil(1) }
t { (12345r/7).truncate(1) }
t { (1r/3).round(1.5) }
t { (1r/3).round(nil) }
t { (1r/3).round(1, 2) }
t { (1r/3).round(1000000000) }
t { (1r/3).divmod(1r/4) }
t { (1r/3) % (1r/4) }
t { (-1r/3).remainder(1r/4) }
t { (1r/3).div(1r/4) }
t { (1r/3).rationalize(1r/100) }
t { (311r/100).rationalize(0.01) }
t { (-311r/100).rationalize(1r/100) }
t { 3.14.rationalize }
t { 0.333.rationalize(0.01) }
t { -0.333.rationalize(1r/100) }
t { 1e300.rationalize }
t { 1e-300.rationalize }
t { 1.5.rationalize("a") }
t { (1r/3).eql?(Rational(2,6)) }
t { (1r).eql?(1) }
t { (1r/3).to_f }
t { (10**400).to_r.to_f }
t { Rational(10**400, 10**399).to_f }
t { (1r/3).inspect }
t { (1r/3).frozen? }
t { (1r/3).integer? }
t { (1r/3).abs }
t { (-1r/3).magnitude }
t { (1r/3).positive? }
t { (1r/3).zero? }
t { Rational.new }
t { Rational.allocate }
t { (1r/3).instance_variables }
t { (1r/3).dup.equal?(1r/3) }
t { (1r/3).step(1, 1r/3).to_a }
t { 1.quo(3) }
t { 1.quo(2.0) }
t { 1.quo(0) }
t { 1.5.quo(2) }
t { 3.numerator }
t { 3.7.numerator }
t { 3.7.denominator }
t { Float::NAN.numerator }
t { Float::INFINITY.denominator }
t { 6.lcm(4) }
t { 6.gcdlcm(4) }
t { 6.gcd(4.0) }
t { 6.gcd("a") }
t { Complex(1, 2) }
t { Complex(1.0, -0.0) }
t { Complex(1) }
t { Complex("1+2i") }
t { Complex("1+2i", exception: false) }
t { Complex("1+2x") }
t { Complex("1+2x", exception: false) }
t { Complex("i") }
t { Complex("-i") }
t { Complex("3i") }
t { Complex("1@2") }
t { Complex("1/2+3/4i") }
t { Complex("1.5e2-2.5e-1i") }
t { Complex("1_0+2_0i") }
t { Complex("1__0") }
t { Complex("") }
t { Complex("1+2i\0") }
t { Complex(nil) }
t { Complex(1, nil) }
t { Complex(:a) }
t { Complex(:a, 1) }
t { Complex(1, :a) }
t { Complex(1, :a, exception: false) }
t { Complex(:a, exception: false) }
t { Complex(Object.new) }
t { Complex(1i, 2i) }
t { Complex(1, 2i) }
t { Complex("1", "2") }
t { Complex("1i", "2i") }
t { Complex(1i) }
t { Complex(Complex(1,0), 0) }
t { Complex(Complex(1,0.0), 0) }
t { Complex.rect(1, 2) }
t { Complex.rect("a") }
t { Complex.rect(1i) }
t { Complex.polar(1, 2) }
t { Complex.polar(1, Math::PI) }
t { Complex.polar(2, Math::PI/2) }
t { Complex.polar(3) }
t { Complex.polar(3, 0) }
t { Complex.polar(-1, 1) }
t { Complex.polar(1, 1r) }
t { Complex.polar(nil) }
t { Complex.new(1) }
t { Complex.allocate }
t { "1+2i".to_c }
t { "1+".to_c }
t { "1+i".to_c }
t { "-".to_c }
t { "i".to_c }
t { "foo".to_c }
t { "3x".to_c }
t { "1@".to_c }
t { "1@-".to_c }
t { "1@2.".to_c }
t { "1.2.3".to_c }
t { "1_i".to_c }
t { "1/2i".to_c }
t { "3+4j".to_c }
t { " 5+6I x".to_c }
t { "1e".to_c }
t { "1e+".to_c }
t { "1/".to_c }
t { "1/0".to_c }
t { "\0".to_c }
t { nil.to_c }
t { 3.to_c }
t { 3.5.to_c }
t { Complex(1,2) + Complex(3,4) }
t { Complex(1,2) + 1 }
t { Complex(1,2) + 1.5 }
t { Complex(1,2) + nil }
t { Complex(1,2) - 1 }
t { 1 - Complex(1,2) }
t { 1.5 * Complex(1,2) }
t { Complex(1,2) * Complex(3,4) }
t { Complex(1,2) * Complex(Float::INFINITY, 0) }
t { Complex(1.0,2) * Complex(Float::INFINITY, 0.0) }
t { Complex(1,2) / Complex(3,4) }
t { Complex(1.0,2) / Complex(3,4) }
t { Complex(1,2) / 2 }
t { Complex(4,2) / 2 }
t { Complex(1,2) / 0 }
t { Complex(1,2) / 0.0 }
t { Complex(1,2).quo(2.0) }
t { Complex(1,2).fdiv(2) }
t { Complex(1,2).fdiv(Complex(1,2)) }
t { Complex(1,2) ** 2 }
t { Complex(1,2) ** -2 }
t { Complex(1,2) ** 0 }
t { Complex(1,2) ** 0.0 }
t { Complex(1,2) ** 1 }
t { Complex(1,2) ** 0.5 }
t { Complex(1,2) ** (1r/2) }
t { Complex(1,2) ** Complex(1,2) }
t { Complex(0,0) ** 2 }
t { Complex(0,0) ** Complex(1,1) }
t { Complex(0,2) ** 3 }
t { Complex(2,2) ** 5 }
t { Complex(2,-2) ** 5 }
t { Complex(-2,2) ** 4 }
t { Complex(-2.0,0) ** 3 }
t { Complex(0,1r/2) ** 3 }
t { Complex(1,2) ** "a" }
t { Complex(3,4) ** 10 }
t { Complex(3,4.0) ** 10 }
t { 2 ** Complex(1,2) }
t { 2.0 ** Complex(1,2) }
t { (1r/2) ** Complex(1,2) }
t { Complex(1,2) == Complex(1,2) }
t { Complex(1,0) == 1 }
t { 1 == Complex(1,0) }
t { Complex(1,2) == "a" }
t { Complex(1,0) <=> 2 }
t { Complex(1,0) <=> Complex(2,0) }
t { Complex(1,2) <=> 2 }
t { Complex(1,0) <=> "a" }
t { Complex(1,2) > 1 }
t { Complex(1,2).positive? }
t { Complex(1,2) % 2 }
t { Complex(1,2).floor }
t { Complex(1,2).to_i }
t { Complex(1,0).to_i }
t { Complex(1,0.0).to_i }
t { Complex(1,2).to_f }
t { Complex(1,0).to_f }
t { Complex(1,0).to_r }
t { Complex(1,2).to_r }
t { Complex(1.5,0).rationalize(1) }
t { Complex(3,4).abs }
t { Complex(3,0).abs }
t { Complex(3,0.0).abs }
t { Complex(0.0,3).abs }
t { Complex(3,4).abs2 }
t { Complex(3,4).arg }
t { Complex(3,4).polar }
t { Complex(3,4).rect }
t { Complex(3,4).conj }
t { Complex(3r/4,5r/6).numerator }
t { Complex(3r/4,5r/6).denominator }
t { Complex(3,4).real? }
t { 3.real? }
t { 3.i }
t { 3.5.i }
t { Complex(1,2).i }
t { Complex(1,2).eql?(Complex(1,2)) }
t { Complex(1,2).eql?(Complex(1.0,2)) }
t { Complex(Float::NAN, Float::INFINITY) }
t { Complex(Float::NAN, -Float::INFINITY).to_s }
t { Complex(1, -0.0).inspect }
t { Complex(1r/2, 3r/4) }
t { Complex(1,2).finite? }
t { Complex(1,Float::INFINITY).infinite? }
t { Complex(1,2).coerce(1) }
t { Complex::I }
t { 3.arg }
t { -3.arg }
t { -3.0.arg }
t { -0.0.arg }
t { Float::NAN.arg }
t { 3.polar }
t { -3.5.polar }
t { 3.abs2 }
t { 3.conj }
t { 3.rect }
t { Math.sqrt(-1) }
t { Math.sqrt(Complex(3,4)) }
t { (-8) ** (1r/3) }
t { (-8.0) ** 1.5 }
t { Complex(1,2).frozen? }
t { Complex(1,2).marshal_dump }
t { Complex(1,2).step(2) }
t { Complex("1+2i ") }
t { Complex("1+2i z") }
t { Complex(1, 2, exception: nil) }
t { Complex(1, 2, 3) }
t { Rational(1, 2, 3) }
t { -3.0.rect }
t { 5.fdiv(3r) }
t { 5.0.divmod(3r) }
t { 5.divmod(3r/2) }
t { 5 % (3r/2) }
t { 5.0 % (3r/2) }
t { 5.div(3r/2) }
t { 5 / (3r/2) }
t { 5 & 3r }
t { Integer(3r) }
t { Integer(7r/2) }
t { Float(7r/2) }
t { Float(Complex(1,2)) }
t { Integer(Complex(1,2)) }
t { 7r.to_int }
t { [1r, 2, 0.5].sort }
t { [1r, 2, 0.5].sum }
t { [1r/3, 2].max }
t { [1i, 2].sum }
t { (1r..3r).include?(2) }
t { (1r..3r).step(1r/2).to_a }
t { 1.step(2, 1r/3).to_a }
t { Math.sqrt(-1) }
t { Math.log(-1) }
t { Math.log(1, -1) }
t { Math.log2(-1) }
t { Math.log10(-1) }
t { Math.acos(2) }
t { Math.asin(2) }
t { Math.acosh(0) }
t { Math.atanh(2) }
t { Math.atanh(1) }
t { Math.gamma(-1) }
t { Math.gamma(-Float::INFINITY) }
t { Math.lgamma(-Float::INFINITY) }
t { Math.log("a") }
t { Math.log(nil) }
t { Math.log(2, "a") }
t { Math.sqrt("1") }
t { Math.sqrt(2**200) }
t { Math.log(2**2000) }
t { Math.log10(10**400) }
t { Math.log2(2**2000) }
t { Math.cbrt(-27) }
t { Math.hypot(3, 4) }
t { Math.atan2(-0.0, -1) }
t { Math.gamma(171) }
t { Math.gamma(0.5) }
t { Math.lgamma(-0.5) }
t { Math.frexp(1234) }
t { Math.ldexp(0.5, 3) }
t { Math.ldexp(0.5, 3.9) }
t { Math.ldexp(0.5, 2**70) }
t { Math.sqrt(4r) }
t { Math.log(8, 2) }
t { Math.log(0) }
t { Math.log(0.0) }
t { Math.log(-0.0) }

t { 1.step(5,"1").size }
t { 1.step(5,"foo").size }
t { 1.1.step(5.1,"0.1").size }
t { 1.step(by: "1", to: 5).size }
t { 1.1.step(5.1,nil).size }
t { 1.step(5, Object.new).size }
t { 1.step(5, :a).size }
t { 1.1.step(5, "1").to_a }
t { 1.step(5, "1").to_a }
t { 1r.step(5,"1").size }
t { 1.step("5",1).size }
t { 1.0.step("5",1).size }
t { 1.0.step("5",1) { } }
t { 1.step(by:"1").size }
t { 1.step(5, "1") }
t { 1.step(by: "1", to: 5) }
t { 1.step("5", by: 2) }
t { 1.step(5, nil) { } }
t { 1.step(5, 0) }
t { 1.step(5, true).size }
t { [->(s) { Complex(s) }, ->(s) { Complex(s, exception: false) }, :to_c.to_proc, ->(s) { Rational(s) }, ->(s) { Rational(s, exception: false) }, :to_r.to_proc, ->(s) { Integer(s) }, ->(s) { Integer(s, 16, exception: false) }, ->(s) { Float(s) }, ->(s) { Float(s, exception: false) }, :to_i.to_proc, :to_f.to_proc, :hex.to_proc, :oct.to_proc, ->(s) { Complex(1, s) }].map { |f| f.call("1".encode("UTF-16")) rescue [$!.class, $!.message] } }
t { [->(s) { Complex(s) }, ->(s) { Complex(s, exception: false) }, :to_c.to_proc, ->(s) { Rational(s) }, ->(s) { Rational(s, exception: false) }, :to_r.to_proc, ->(s) { Integer(s) }, ->(s) { Integer(s, 16, exception: false) }, ->(s) { Float(s) }, ->(s) { Float(s, exception: false) }, :to_i.to_proc, :to_f.to_proc, :hex.to_proc, :oct.to_proc, ->(s) { Complex(1, s) }].map { |f| f.call("ab".encode("UTF-16LE")) rescue [$!.class, $!.message] } }
t { [->(s) { Complex(s) }, ->(s) { Complex(s, exception: false) }, :to_c.to_proc, ->(s) { Rational(s) }, ->(s) { Rational(s, exception: false) }, :to_r.to_proc, ->(s) { Integer(s) }, ->(s) { Integer(s, 16, exception: false) }, ->(s) { Float(s) }, ->(s) { Float(s, exception: false) }, :to_i.to_proc, :to_f.to_proc, :hex.to_proc, :oct.to_proc, ->(s) { Complex(1, s) }].map { |f| f.call("\0") rescue [$!.class, $!.message] } }
t { [->(s) { Complex(s) }, ->(s) { Complex(s, exception: false) }, :to_c.to_proc, ->(s) { Rational(s) }, ->(s) { Rational(s, exception: false) }, :to_r.to_proc, ->(s) { Integer(s) }, ->(s) { Integer(s, 16, exception: false) }, ->(s) { Float(s) }, ->(s) { Float(s, exception: false) }, :to_i.to_proc, :to_f.to_proc, :hex.to_proc, :oct.to_proc, ->(s) { Complex(1, s) }].map { |f| f.call("1\0") rescue [$!.class, $!.message] } }
t { [->(s) { Complex(s) }, ->(s) { Complex(s, exception: false) }, :to_c.to_proc, ->(s) { Rational(s) }, ->(s) { Rational(s, exception: false) }, :to_r.to_proc, ->(s) { Integer(s) }, ->(s) { Integer(s, 16, exception: false) }, ->(s) { Float(s) }, ->(s) { Float(s, exception: false) }, :to_i.to_proc, :to_f.to_proc, :hex.to_proc, :oct.to_proc, ->(s) { Complex(1, s) }].map { |f| f.call("1".encode("UTF-16BE")) rescue [$!.class, $!.message] } }
t { [1r/3 + 1r/6, 1r/3 - 1, 2r * 3, 2r/4 * 2/3, 1r / -3, 3r.quo(-6), 1r <=> 2, 1r/3 <=> 1r/3, -1r/3 <=> -1r/2, 0r / 5, 1r + 0.5, 1r * 2i] }
t { [(1r / 0 rescue $!), (1r / 0r rescue $!), 1r / 0.0, (1r + nil rescue $!), (1r * "a" rescue $!), (1r / Object.new rescue $!.class), 1r <=> "a", (1r + nil rescue $!.backtrace.map { |l| l[/in .*/] }.first(2)), (1r / 0 rescue $!.backtrace.map { |l| l[/in .*/] }.first(2))] }
t { n = 2**29; m = 2**31; [n, n + 1, 2 * n - 1, 2 * n, 2 * n + 1, m, m**2 + 1, m**3].product([3, 2 * n - 1, 2 * n, m + 1, m**2]).map { |a, b| x = Rational(a, b); y = Rational(-b, a + 7); [x + y, x - y, x * y, x / y, x <=> y] } }
t { [Rational(6, -4), Rational(-6, -4), Rational(0, -4), Rational(5), (Rational(1, 0) rescue $!), Rational(4611686018427387903, 3), Rational(-4611686018427387904, 2), Rational(1, -4611686018427387904), Rational(2**64, 2**60), (Rational(nil) rescue $!), Rational(1, 2, exception: false), Rational("1/3", 2)] }
t { [12.gcd(18), -12.gcd(18), 0.gcd(0), 0.gcd(-5), 4611686018427387903.gcd(4611686018427387903), (-4611686018427387904).gcd(0), (-4611686018427387904).gcd(-4611686018427387904), (2**64).gcd(6), 6.gcd(2**64), 7.lcm(-3), (5.gcd(1.0) rescue $!)] }
t { [[3r, 2r**70, 1r/2, -1r].sort, [3r, 2r**70, 1r/2].max, [1r/2, 2r**80].sum, [2r**70, 1].inject(:+), (1r..2r**70).include?(2r**69), [1r, nil].sort_by { |x| x || 2r**70 }] }
t { [Math.sqrt(4), Math.sqrt(-4+0i), Math.sqrt(Complex(3, -4)), Math.sqrt(Complex(3, -0.0)), (Math.sqrt(-1) rescue $!), (Math.sqrt("a") rescue $!), (Math.sqrt(nil) rescue $!), Math.sqrt(2**200), Math.sqrt(1r/4), Math.method(:sqrt).arity, Object.new.extend(Math).send(:sqrt, 9)] }
t { [3.pow(200, 13), 3.pow(2**64 - 1, 97), 3.pow(2**64, 97), 3.pow(2**63, 97), 3.pow(2**90, 97), 3.pow(0, 97), 2.pow(100, 2**40), -3.pow(5, 7), 3.pow(5, -7), 3.pow(5, 1), 0.pow(0, 5), 12345678901234567890.pow(99, 1000)] }
