def t; p yield; rescue Exception => e; puts "#{e.class}: #{e.message}"; end
class A; def to_f; 3; end;end
class B; def to_f; 3.5; end;end
class C < Numeric; def to_f; 3; end;end
class D < Numeric; end
class S; def to_str; "2.5"; end;end
class SS; def to_str; "zz"; end; def to_f; 1.5;end;end
[nil,true,false,Object.new,A.new,B.new,C.new,D.new,S.new,SS.new,:a,[],"1\0"].each{|v| t{Float(v)}; t{Float(v,exception: false)}}

t{Float(nil, exception: 1)}
def t; p yield; rescue Exception => e; p [e.class, e.message]; end
t{Float(nil)};t{Float(:a)};t{Float(Object.new)};t{Float([])};t{Float(true)}
o=Object.new; def o.to_f = 3; t{Float(o)}
t{Float("x", exception: false)}; t{Float(nil, exception: false)}; t{Float(o, exception: false)}; t{Float(Object.new, exception: false)}; t{Float("1", exception: 3)}
t{"0x1A".to_f}; t{"1_000.5_5".to_f}; t{"_1".to_f}; t{"1e400".to_f}; t{"  12abc".to_f}; t{"-".to_f}; t{"-0".to_f}; t{"Infinity".to_f};t{"NaN".to_f}
t{"0"*300+"1.5"} ; t{("0"*300+"1.5").to_f}; t{("1"*400).to_f}; t{Float("")}; t{Float("1"*100)}
t{format("%f", 10**30)}; t{format("%.3f", Rational(1,3))}; t{format("%+08.2f|% f|%-10.1f|", 3, -2, 1r/2)}; t{format("%#.0f %#g %#x", 1.0, 1.0,255)}
t{format("%a %A %.3a %020a", 1.5, 255.75, 3.14159, -0.1)}; t{format("%+e % E %010.3g", 12345.678, 0.00012, 1e-10)}
t{format("%010f|%-10f|%+f|% f|% 10.2f|%05f", Float::INFINITY, -Float::INFINITY, Float::NAN, Float::NAN, Float::INFINITY, -Float::INFINITY)}
t{format("%.20f", 0.1)}; t{format("%.0f %.0f", 0.5, 1.5)}; t{format("%.2f %.1f", 2.345, 99.55)}; t{format("%f", "1.5")};t{format("%f", nil)}; t{format("%.f", 2.5)}; t{format("%5.f|%-5d|",2.5,3)}
t{format("%.500f", 1e-300)}; t{format("%f", 1e300)}; t{format("%g %g %g %G", 1e100, 100000.0, 1000000.0, 1e-5)}; t{format("%s", 1e20)}; t{format("%.0e", 15.0)}; t{format("%#.0e", 15.0)}
t{1e23.to_s};t{1e22.to_s};t{5e-324.to_s};t{0.0001.to_s};t{0.00001.to_s};t{-0.0.to_s};t{123456789.123456789.to_s};t{1.0e2.inspect}
t{[1.5, 2e-9].inspect}; t{{a: 1e16}.inspect}
t{Float("é")}; t{Float("a\nb")}; t{Float("")}; t{Float("1",exception: nil)}
