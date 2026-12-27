# Time and the clocks, in several zones.
def t
  r = begin
    yield.inspect
  rescue Exception => e
    "#{e.class}: #{e.message.b}"
  end
  puts r
end

ENV["TZ"] = "Europe/London"
t { Time.at(0).utc }
t { Time.at(0).utc.to_a }
t { Time.at(1.1).utc.nsec }
t { Time.at(1.1).utc.inspect }
t { Time.at(Rational(1, 3)).utc.inspect }
t { Time.at(Rational(1, 3)).utc.strftime("%s %N %12N %3N %L %20N") }
t { Time.at(-1, 500, :millisecond).utc.inspect }
t { Time.at(5, 7, :nsec).utc.inspect }
t { Time.at(5, 7.5, :nsec).utc.inspect }
t { Time.at(5, 7.5).utc.inspect }
t { Time.at(5, 7, :foo) }
t { Time.at("0") }
t { Time.at(nil) }
t { Time.at(5, nil) }
t { Time.at(5, false) }
t { Time.at(Time.at(3), 5) }
t { Time.at(1, in: "+09:00").to_s }
t { Time.at(1, in: "-00:00").to_s }
t { Time.at(1, in: "UTC").inspect }
t { Time.at(1, in: "Z").utc? }
t { Time.at(1, in: "A").inspect }
t { Time.at(1, in: "J") }
t { Time.at(1, in: "M").inspect }
t { Time.at(1, in: "N").inspect }
t { Time.at(1, in: "Y").inspect }
t { Time.at(1, in: "+9") }
t { Time.at(1, in: "+09").inspect }
t { Time.at(1, in: "+0930").inspect }
t { Time.at(1, in: "+093012").inspect }
t { Time.at(1, in: "+09:30:12").inspect }
t { Time.at(1, in: "+09:60") }
t { Time.at(1, in: "+24:00") }
t { Time.at(1, in: "+23:59:59").inspect }
t { Time.at(1, in: 86400) }
t { Time.at(1, in: 3600.5).inspect }
t { Time.at(1, in: Rational(1, 3)).to_a }
t { Time.at(1, in: "Asia/Tokyo") }
t { Time.at(1, in: nil).to_i }
t { Time.new(2000) }
t { Time.new(2000, 13) }
t { Time.new(2000, 0) }
t { Time.new(2000, 16) }
t { Time.new(2000, "jan", 5, 6, 7, 8.25, "+01:00").inspect }
t { Time.new(2000, "Feb", "05", "06", "07", "08", "+01:00").inspect }
t { Time.new(2000, 1, 32) }
t { Time.new(2000, 1, 0) }
t { Time.new(2000, 1, 1, 25) }
t { Time.new(2000, 1, 1, 24, 0, 0, "UTC").inspect }
t { Time.new(2000, 1, 1, 24, 0, 0).inspect }
t { Time.new(2000, 1, 1, 24, 1, 0) }
t { Time.new(2000, 1, 1, 23, 60, 0) }
t { Time.new(2000, 1, 1, 23, 59, 60, "UTC").sec }
t { Time.new(2000, 1, 1, 23, 59, 60, "UTC").inspect }
t { Time.new(2000, 1, 1, 23, 59, 60, "+01:00").inspect }
t { Time.new(2000, 1, 1, 23, 59, 61) }
t { Time.new(2000, 2, 31, 0, 0, 0, "UTC").inspect }
t { Time.new(2000, 2, 31, 0, 0, 0, "UTC").yday }
t { Time.new(2000, 2, 31, 0, 0, 0, "+00:00").inspect }
t { Time.new(2000, 2, 31).inspect }
t { Time.new(2000, 1, 1, 0, 0, -1) }
t { Time.new(2000, 1, 1, 0, 0, 0, "+01:00", in: "+02:00") }
t { Time.new(2000, 1, 1, 0, 0, 0, in: "+02:00").inspect }
t { Time.new(2000, 1, 1, in: "+02:00").zone }
t { Time.new(2000, 1, 1, in: "UTC").zone }
t { Time.new(2000, 6, 1).zone }
t { Time.new(2000, 6, 1).isdst }
t { Time.new(2000, 1, 1, nil, nil, nil, nil).inspect }
t { Time.new("2000-12-31 23:59:59.5 +0900").inspect }
t { Time.new("2000-12-31 23:59:59.5+0900").inspect }
t { Time.new("2000-12-31T23:59:59Z").inspect }
t { Time.new("2000-12-31 23:59:59", in: "+01:00").inspect }
t { Time.new("2000-12-31 23:59:59 +0900", in: "+01:00").inspect }
t { Time.new("2000-12-31 23:59:59.123456789012", in: "UTC").inspect }
t { Time.new("2000-12-31 23:59:59.123456789012", in: "UTC", precision: 12).inspect }
t { Time.new("2000-12-31 23:59:59.123456789012", in: "UTC", precision: 3).inspect }
t { Time.new("2000-12-31 23:59:59.123456789012", in: "UTC", precision: nil).inspect }
t { Time.new("2000-12-31 23:59:59.") }
t { Time.new("2000-12-31 23:59:59.é") }
t { Time.new("2000-12-31 23:59") }
t { Time.new("2000-12-31 23") }
t { Time.new("2000-12-31 23.5") }
t { Time.new("2000-12-31 23:59.5") }
t { Time.new("2000-12-31") }
t { Time.new("2000-12") }
t { Time.new("2000").inspect }
t { Time.new("200") }
t { Time.new("+2000").inspect }
t { Time.new("-2000", in: "UTC").inspect }
t { Time.new("20001", in: "UTC").inspect }
t { Time.new(" 2000") }
t { Time.new("2000 ") }
t { Time.new("abc") }
t { Time.new("") }
t { Time.new("2000-1-1 00:00:00") }
t { Time.new("2000-01-1 00:00:00") }
t { Time.new("2000-01-011 00:00:00") }
t { Time.new("2000-13-01 00:00:00") }
t { Time.new("2000-99-01 00:00:00") }
t { Time.new("2000-01-01 25:00:00") }
t { Time.new("2000-01-01 00:00:61") }
t { Time.new("2000-01-01 00:00:00 +01:00 x") }
t { Time.new("2000-01-01 00:00:00 +0") }
t { Time.new("2000-01-01 00:00:0") }
t { Time.new("2000-01-01T00:00:00").inspect }
t { Time.new("2000-01-01T") }
t { Time.new("2000-12-31 23:59:59".encode("UTF-16LE")) }
t { Time.utc(2000, 2, 30) }
t { Time.utc(2000, 4, 31) }
t { Time.utc(2001, 2, 31).to_a }
t { Time.utc(2000, 1, 32) }
t { Time.utc }
t { Time.utc(1, 2, 3, 4, 5, 6, 7, 8, 9) }
t { Time.utc(1, 2, 3, 4, 5, 6, 7, 8, 9, 10).inspect }
t { Time.utc(2000, 1, 1, 20, 15, 1, 123).inspect }
t { Time.utc(2000, 1, 1, 20, 15, 1, 123.5).inspect }
t { Time.utc(2000, 1, 1, 20, 15, 1.5).inspect }
t { Time.utc(2000, 1, 1, 20, 15, 1.5, 3).inspect }
t { Time.utc(2000, 1, 1, 20, 15, 1, 1000000) }
t { Time.utc(2000, 1, 1, 20, 15, 1, -1) }
t { Time.utc("2000", "1", "1", "20", "15", "1", "7").inspect }
t { Time.utc("x") }
t { Time.utc(nil) }
t { Time.utc(2000, "foo") }
t { Time.utc(2000, Object.new) }
t { Time.utc(-1, 1, 1).inspect }
t { Time.utc(-10000, 1, 1).to_i }
t { Time.utc(10**20, 3, 4, 5, 6, 7).inspect }
t { Time.utc(10**20, 3, 4, 5, 6, 7).to_a }
t { Time.utc(-10**20, 3, 4, 5, 6, 7).strftime("%Y %C %y %G %g %V %s %j %a") }
t { Time.at(10**25).utc.inspect }
t { Time.at(-10**25).utc.inspect }
t { Time.at(10**25).inspect }
t { Time.at(-10**25).inspect }
t { Time.local(10**20, 7, 4, 5, 6, 7).inspect }
t { Time.local(10**20, 1, 4, 5, 6, 7).inspect }
t { Time.local(-10**20, 7, 4, 5, 6, 7).inspect }
t { Time.local(2**33, 7, 4, 5, 6, 7).inspect }
t { Time.local(5000, 7, 4).inspect }
t { Time.local(1, 1, 1).inspect }
t { Time.local(1500, 7, 4).inspect }
t { Time.local(2000, 3, 26, 1, 30).inspect }
t { Time.local(2000, 10, 29, 1, 30).inspect }
t { Time.new(2000, 10, 29, 1, 30, 0, :dst).inspect }
t { Time.new(2000, 10, 29, 1, 30, 0, :std).inspect }
t { Time.local(0, 30, 1, 29, 10, 2000, nil, nil, true, nil).inspect }
t { Time.local(0, 30, 1, 29, 10, 2000, nil, nil, false, nil).inspect }
t { Time.at(0).round(3).inspect }
t { Time.at(Rational(10**10 + 5, 10**10)).utc.round(9).inspect }
t { Time.at(Rational(10**10 + 5, 10**10)).utc.round(10).inspect }
t { Time.at(1.55555).utc.round(2).inspect }
t { Time.at(1.5).utc.round.inspect }
t { Time.at(-1.5).utc.round.inspect }
t { Time.at(1.55555).utc.floor(2).inspect }
t { Time.at(1.55555).utc.ceil(2).inspect }
t { Time.at(1.55555).utc.ceil(12).inspect }
t { Time.at(1).utc.ceil.inspect }
t { Time.at(1).round(-1) }
t { Time.at(1).round("x") }
t { Time.at(1).round(2**70) }
t { (Time.at(1).utc + 1.1).inspect }
t { (Time.at(1).utc + Rational(1, 3)).inspect }
t { (Time.at(1).utc - Rational(1, 3)).inspect }
t { Time.at(1) + Time.at(1) }
t { Time.at(1) + nil }
t { Time.at(1) - "x" }
t { Time.at(5) - Time.at(3.5) }
t { Time.at(5) - Time.at(Rational(1, 3)) }
t { Time.at(10**20) - Time.at(3.5) }
t { (Time.at(5, in: "+09:00") + 1).inspect }
t { Time.at(1) <=> Time.at(1.5) }
t { Time.at(1) <=> 1 }
t { Time.at(1) == 1 }
t { Time.at(1) == Time.at(1).utc }
t { Time.at(1).eql?(Time.at(1.0)) }
t { Time.at(1).eql?(1) }
t { Time.at(1).hash == Time.at(1).utc.hash }
t { Time.at(1) < 5 }
t { Time.at(1).between?(Time.at(0), Time.at(2)) }
t { Time.at(1.25).to_f }
t { Time.at(1.25).to_r }
t { Time.at(1).to_r }
t { Time.at(1.25).usec }
t { Time.at(1.25).subsec }
t { Time.at(1).subsec }
t { Time.at(Rational(1, 3)).usec }
t { Time.at(Rational(1, 3)).nsec }
t { Time.at(Rational(1, 3)).to_f }
t { Time.at(-0.5).to_i }
t { Time.at(1, in: "+01:00").utc_offset }
t { Time.at(1).utc.utc_offset }
t { Time.at(1).gmtoff }
t { Time.at(0).utc.deconstruct_keys(nil) }
t { Time.at(0).utc.deconstruct_keys([:year, :foo, "x", :dst, :zone, :subsec]) }
t { Time.at(0).deconstruct_keys(5) }
t { Time.at(0).utc.sunday? }
t { Time.at(0).utc.thursday? }
t { Time.at(0).utc.ctime }
t { Time.at(0).utc.localtime.inspect }
t { Time.at(0).utc.localtime("+03:00").inspect }
t { Time.at(0).utc.getlocal("+03:00").zone }
t { Time.at(0).utc.getlocal(3600).inspect }
t { Time.at(0).utc.getlocal("x") }
t { Time.at(0).utc.getlocal(Object.new) }
t { Time.at(0).getlocal("-00:00").inspect }
t { Time.at(0).getutc.inspect }
t { Time.at(0).freeze.getutc.inspect }
t { Time.at(0).freeze.localtime.inspect }
t { Time.at(0).freeze.utc }
t { Time.at(0).utc.freeze.utc.inspect }
t { Time.at(0).utc.freeze.localtime }
t { Time.at(0).freeze.year }
t { Time.at(0).dup.inspect }
t { Time.at(0).clone.inspect }
t { Time.at(0).utc.dup.utc? }
t { Time.allocate.to_i }
t { Time.allocate.inspect }
t { Time.allocate.year }
t { Time.allocate + 1 }
t { Time.allocate == 1 }
t { Time.at(0).send(:initialize) }
t { Time.at(0).send(:initialize_copy, Time.at(3)) }
t { Time.at(0).send(:initialize_copy, 3) }
t { Time.instance_method(:initialize).arity }
t { Time.method(:at).parameters }
t { Time.method(:now).parameters }
t { Time.instance_methods(false).sort }
t { Time.private_instance_methods(false).sort }
t { Time.singleton_methods(false).sort }
t { Time.constants }
t { Time.ancestors.include?(Comparable) }
t { Time.at(0).instance_variables }
t { Time.at(0).zone.encoding }
t { Time.at(0).utc.zone.encoding }
t { Time.at(0).utc.to_s.encoding }
t { Time.at(0).utc.inspect.encoding }
t { Time.at(0).utc.strftime("%Y".b).encoding }
t { Time.at(0).utc.strftime("%Yé") }
t { Time.at(0).utc.strftime("") }
t { Time.at(0).utc.strftime(nil) }
t { Time.at(0).utc.strftime("%Y".encode("UTF-16LE")) }
t { Time.at(2**62).utc.inspect }
t { Time.at(2**62).inspect }
t { Time.at(2**63).inspect }
t { Time.at(-2**63).inspect }
t { Time.at(67767976233532799).inspect }
t { Time.at(67768036191676799).utc.inspect }
t { Time.at(9223372036).utc.inspect }
t { Time.at(9223372037).utc.inspect }
t { Time.at(4611686018).utc.inspect }
t { Time.at(4611686019, 5, :nsec).utc.inspect }
t { Time.at(-4611686019, 5, :nsec).utc.inspect }
t { Time.at(Float::NAN) }
t { Time.at(Float::INFINITY) }
t { Time.at(1e30).utc.inspect }
t { Process.clock_gettime(Process::CLOCK_REALTIME).class }
t { Process.clock_gettime(Process::CLOCK_REALTIME, :second).class }
t { Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond) - Time.now.to_i * 10**9 < 3 * 10**9 }
t { Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond).class }
t { Process.clock_gettime(Process::CLOCK_MONOTONIC, :foo) }
t { Process.clock_gettime(9999) }
t { Process.clock_gettime(:foo) }
t { Process.clock_gettime("x") }
t { Process.clock_gettime(nil) }
t { Process.clock_gettime(1.5).class }
t { Process.clock_gettime }
t { Process.clock_getres(Process::CLOCK_MONOTONIC) }
t { Process.clock_getres(Process::CLOCK_MONOTONIC, :hertz) }
t { Process.clock_getres(Process::CLOCK_MONOTONIC, :nanosecond) }
t { Process.clock_getres(:TIMES_BASED_CLOCK_MONOTONIC, :hertz) }
t { Process.clock_getres(:TIMES_BASED_CLOCK_MONOTONIC) }
t { Process.clock_getres(:CLOCK_BASED_CLOCK_PROCESS_CPUTIME_ID, :millisecond) }
t { Process.clock_getres(:GETTIMEOFDAY_BASED_CLOCK_REALTIME, :microsecond) }
t { Process.clock_getres(9999) }
t { [:GETTIMEOFDAY_BASED_CLOCK_REALTIME, :TIME_BASED_CLOCK_REALTIME, :TIMES_BASED_CLOCK_MONOTONIC, :GETRUSAGE_BASED_CLOCK_PROCESS_CPUTIME_ID, :TIMES_BASED_CLOCK_PROCESS_CPUTIME_ID, :CLOCK_BASED_CLOCK_PROCESS_CPUTIME_ID].map { |c| Process.clock_gettime(c).class } }
t { (Process.clock_gettime(:TIMES_BASED_CLOCK_MONOTONIC, :second) - Process.clock_gettime(:TIMES_BASED_CLOCK_MONOTONIC)).abs < 2 }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%a|%A|%b|%B|%c|%C|%d|%D|%e|%F|%g|%G|%h|%H|%I|%j|%k|%l|%L|%m|%M|%n|%N|%p|%P|%r|%R|%s|%S|%t|%T|%u|%U|%v|%V|%w|%W|%x|%X|%y|%Y|%z|%Z|%%|%+|%Q|%E|%f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%-a|%-A|%-b|%-B|%-c|%-C|%-d|%-D|%-e|%-F|%-g|%-G|%-h|%-H|%-I|%-j|%-k|%-l|%-L|%-m|%-M|%-n|%-N|%-p|%-P|%-r|%-R|%-s|%-S|%-t|%-T|%-u|%-U|%-v|%-V|%-w|%-W|%-x|%-X|%-y|%-Y|%-z|%-Z|%-%|%-+|%-Q|%-E|%-f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%0a|%0A|%0b|%0B|%0c|%0C|%0d|%0D|%0e|%0F|%0g|%0G|%0h|%0H|%0I|%0j|%0k|%0l|%0L|%0m|%0M|%0n|%0N|%0p|%0P|%0r|%0R|%0s|%0S|%0t|%0T|%0u|%0U|%0v|%0V|%0w|%0W|%0x|%0X|%0y|%0Y|%0z|%0Z|%0%|%0+|%0Q|%0E|%0f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%_a|%_A|%_b|%_B|%_c|%_C|%_d|%_D|%_e|%_F|%_g|%_G|%_h|%_H|%_I|%_j|%_k|%_l|%_L|%_m|%_M|%_n|%_N|%_p|%_P|%_r|%_R|%_s|%_S|%_t|%_T|%_u|%_U|%_v|%_V|%_w|%_W|%_x|%_X|%_y|%_Y|%_z|%_Z|%_%|%_+|%_Q|%_E|%_f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%^a|%^A|%^b|%^B|%^c|%^C|%^d|%^D|%^e|%^F|%^g|%^G|%^h|%^H|%^I|%^j|%^k|%^l|%^L|%^m|%^M|%^n|%^N|%^p|%^P|%^r|%^R|%^s|%^S|%^t|%^T|%^u|%^U|%^v|%^V|%^w|%^W|%^x|%^X|%^y|%^Y|%^z|%^Z|%^%|%^+|%^Q|%^E|%^f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%#a|%#A|%#b|%#B|%#c|%#C|%#d|%#D|%#e|%#F|%#g|%#G|%#h|%#H|%#I|%#j|%#k|%#l|%#L|%#m|%#M|%#n|%#N|%#p|%#P|%#r|%#R|%#s|%#S|%#t|%#T|%#u|%#U|%#v|%#V|%#w|%#W|%#x|%#X|%#y|%#Y|%#z|%#Z|%#%|%#+|%#Q|%#E|%#f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%5a|%5A|%5b|%5B|%5c|%5C|%5d|%5D|%5e|%5F|%5g|%5G|%5h|%5H|%5I|%5j|%5k|%5l|%5L|%5m|%5M|%5n|%5N|%5p|%5P|%5r|%5R|%5s|%5S|%5t|%5T|%5u|%5U|%5v|%5V|%5w|%5W|%5x|%5X|%5y|%5Y|%5z|%5Z|%5%|%5+|%5Q|%5E|%5f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%10a|%10A|%10b|%10B|%10c|%10C|%10d|%10D|%10e|%10F|%10g|%10G|%10h|%10H|%10I|%10j|%10k|%10l|%10L|%10m|%10M|%10n|%10N|%10p|%10P|%10r|%10R|%10s|%10S|%10t|%10T|%10u|%10U|%10v|%10V|%10w|%10W|%10x|%10X|%10y|%10Y|%10z|%10Z|%10%|%10+|%10Q|%10E|%10f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%05a|%05A|%05b|%05B|%05c|%05C|%05d|%05D|%05e|%05F|%05g|%05G|%05h|%05H|%05I|%05j|%05k|%05l|%05L|%05m|%05M|%05n|%05N|%05p|%05P|%05r|%05R|%05s|%05S|%05t|%05T|%05u|%05U|%05v|%05V|%05w|%05W|%05x|%05X|%05y|%05Y|%05z|%05Z|%05%|%05+|%05Q|%05E|%05f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%_10a|%_10A|%_10b|%_10B|%_10c|%_10C|%_10d|%_10D|%_10e|%_10F|%_10g|%_10G|%_10h|%_10H|%_10I|%_10j|%_10k|%_10l|%_10L|%_10m|%_10M|%_10n|%_10N|%_10p|%_10P|%_10r|%_10R|%_10s|%_10S|%_10t|%_10T|%_10u|%_10U|%_10v|%_10V|%_10w|%_10W|%_10x|%_10X|%_10y|%_10Y|%_10z|%_10Z|%_10%|%_10+|%_10Q|%_10E|%_10f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%-10a|%-10A|%-10b|%-10B|%-10c|%-10C|%-10d|%-10D|%-10e|%-10F|%-10g|%-10G|%-10h|%-10H|%-10I|%-10j|%-10k|%-10l|%-10L|%-10m|%-10M|%-10n|%-10N|%-10p|%-10P|%-10r|%-10R|%-10s|%-10S|%-10t|%-10T|%-10u|%-10U|%-10v|%-10V|%-10w|%-10W|%-10x|%-10X|%-10y|%-10Y|%-10z|%-10Z|%-10%|%-10+|%-10Q|%-10E|%-10f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%^10a|%^10A|%^10b|%^10B|%^10c|%^10C|%^10d|%^10D|%^10e|%^10F|%^10g|%^10G|%^10h|%^10H|%^10I|%^10j|%^10k|%^10l|%^10L|%^10m|%^10M|%^10n|%^10N|%^10p|%^10P|%^10r|%^10R|%^10s|%^10S|%^10t|%^10T|%^10u|%^10U|%^10v|%^10V|%^10w|%^10W|%^10x|%^10X|%^10y|%^10Y|%^10z|%^10Z|%^10%|%^10+|%^10Q|%^10E|%^10f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%#10a|%#10A|%#10b|%#10B|%#10c|%#10C|%#10d|%#10D|%#10e|%#10F|%#10g|%#10G|%#10h|%#10H|%#10I|%#10j|%#10k|%#10l|%#10L|%#10m|%#10M|%#10n|%#10N|%#10p|%#10P|%#10r|%#10R|%#10s|%#10S|%#10t|%#10T|%#10u|%#10U|%#10v|%#10V|%#10w|%#10W|%#10x|%#10X|%#10y|%#10Y|%#10z|%#10Z|%#10%|%#10+|%#10Q|%#10E|%#10f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%010a|%010A|%010b|%010B|%010c|%010C|%010d|%010D|%010e|%010F|%010g|%010G|%010h|%010H|%010I|%010j|%010k|%010l|%010L|%010m|%010M|%010n|%010N|%010p|%010P|%010r|%010R|%010s|%010S|%010t|%010T|%010u|%010U|%010v|%010V|%010w|%010W|%010x|%010X|%010y|%010Y|%010z|%010Z|%010%|%010+|%010Q|%010E|%010f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%^#a|%^#A|%^#b|%^#B|%^#c|%^#C|%^#d|%^#D|%^#e|%^#F|%^#g|%^#G|%^#h|%^#H|%^#I|%^#j|%^#k|%^#l|%^#L|%^#m|%^#M|%^#n|%^#N|%^#p|%^#P|%^#r|%^#R|%^#s|%^#S|%^#t|%^#T|%^#u|%^#U|%^#v|%^#V|%^#w|%^#W|%^#x|%^#X|%^#y|%^#Y|%^#z|%^#Z|%^#%|%^#+|%^#Q|%^#E|%^#f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%-^a|%-^A|%-^b|%-^B|%-^c|%-^C|%-^d|%-^D|%-^e|%-^F|%-^g|%-^G|%-^h|%-^H|%-^I|%-^j|%-^k|%-^l|%-^L|%-^m|%-^M|%-^n|%-^N|%-^p|%-^P|%-^r|%-^R|%-^s|%-^S|%-^t|%-^T|%-^u|%-^U|%-^v|%-^V|%-^w|%-^W|%-^x|%-^X|%-^y|%-^Y|%-^z|%-^Z|%-^%|%-^+|%-^Q|%-^E|%-^f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%5-a|%5-A|%5-b|%5-B|%5-c|%5-C|%5-d|%5-D|%5-e|%5-F|%5-g|%5-G|%5-h|%5-H|%5-I|%5-j|%5-k|%5-l|%5-L|%5-m|%5-M|%5-n|%5-N|%5-p|%5-P|%5-r|%5-R|%5-s|%5-S|%5-t|%5-T|%5-u|%5-U|%5-v|%5-V|%5-w|%5-W|%5-x|%5-X|%5-y|%5-Y|%5-z|%5-Z|%5-%|%5-+|%5-Q|%5-E|%5-f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%10^a|%10^A|%10^b|%10^B|%10^c|%10^C|%10^d|%10^D|%10^e|%10^F|%10^g|%10^G|%10^h|%10^H|%10^I|%10^j|%10^k|%10^l|%10^L|%10^m|%10^M|%10^n|%10^N|%10^p|%10^P|%10^r|%10^R|%10^s|%10^S|%10^t|%10^T|%10^u|%10^U|%10^v|%10^V|%10^w|%10^W|%10^x|%10^X|%10^y|%10^Y|%10^z|%10^Z|%10^%|%10^+|%10^Q|%10^E|%10^f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%3a|%3A|%3b|%3B|%3c|%3C|%3d|%3D|%3e|%3F|%3g|%3G|%3h|%3H|%3I|%3j|%3k|%3l|%3L|%3m|%3M|%3n|%3N|%3p|%3P|%3r|%3R|%3s|%3S|%3t|%3T|%3u|%3U|%3v|%3V|%3w|%3W|%3x|%3X|%3y|%3Y|%3z|%3Z|%3%|%3+|%3Q|%3E|%3f") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%Ea|%EA|%Eb|%EB|%Ec|%EC|%Ed|%ED|%Ee|%EF|%Eg|%EG|%Eh|%EH|%EI|%Ej|%Ek|%El|%EL|%Em|%EM|%En|%EN|%Ep|%EP|%Er|%ER|%Es|%ES|%Et|%ET|%Eu|%EU|%Ev|%EV|%Ew|%EW|%Ex|%EX|%Ey|%EY|%Ez|%EZ|%E%|%E+|%EQ|%EE|%Ef") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%Oa|%OA|%Ob|%OB|%Oc|%OC|%Od|%OD|%Oe|%OF|%Og|%OG|%Oh|%OH|%OI|%Oj|%Ok|%Ol|%OL|%Om|%OM|%On|%ON|%Op|%OP|%Or|%OR|%Os|%OS|%Ot|%OT|%Ou|%OU|%Ov|%OV|%Ow|%OW|%Ox|%OX|%Oy|%OY|%Oz|%OZ|%O%|%O+|%OQ|%OE|%Of") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%:z|%::z|%:::z|%::::z|%10:z|%_10:z|%-:z|%_:z|%010::z|%_12::z|%3:::z|%-z|%_z|%_5z|%:") }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%-").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%:").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%5").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%1000000d x").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%100000000d").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%99999999999d").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%2147483647Y").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%2147483647N").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%2147483647%").size }
t { Time.utc(2000,1,2,3,4,5,678901).strftime("%10000000c").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%a|%A|%b|%B|%c|%C|%d|%D|%e|%F|%g|%G|%h|%H|%I|%j|%k|%l|%L|%m|%M|%n|%N|%p|%P|%r|%R|%s|%S|%t|%T|%u|%U|%v|%V|%w|%W|%x|%X|%y|%Y|%z|%Z|%%|%+|%Q|%E|%f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%-a|%-A|%-b|%-B|%-c|%-C|%-d|%-D|%-e|%-F|%-g|%-G|%-h|%-H|%-I|%-j|%-k|%-l|%-L|%-m|%-M|%-n|%-N|%-p|%-P|%-r|%-R|%-s|%-S|%-t|%-T|%-u|%-U|%-v|%-V|%-w|%-W|%-x|%-X|%-y|%-Y|%-z|%-Z|%-%|%-+|%-Q|%-E|%-f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%0a|%0A|%0b|%0B|%0c|%0C|%0d|%0D|%0e|%0F|%0g|%0G|%0h|%0H|%0I|%0j|%0k|%0l|%0L|%0m|%0M|%0n|%0N|%0p|%0P|%0r|%0R|%0s|%0S|%0t|%0T|%0u|%0U|%0v|%0V|%0w|%0W|%0x|%0X|%0y|%0Y|%0z|%0Z|%0%|%0+|%0Q|%0E|%0f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%_a|%_A|%_b|%_B|%_c|%_C|%_d|%_D|%_e|%_F|%_g|%_G|%_h|%_H|%_I|%_j|%_k|%_l|%_L|%_m|%_M|%_n|%_N|%_p|%_P|%_r|%_R|%_s|%_S|%_t|%_T|%_u|%_U|%_v|%_V|%_w|%_W|%_x|%_X|%_y|%_Y|%_z|%_Z|%_%|%_+|%_Q|%_E|%_f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%^a|%^A|%^b|%^B|%^c|%^C|%^d|%^D|%^e|%^F|%^g|%^G|%^h|%^H|%^I|%^j|%^k|%^l|%^L|%^m|%^M|%^n|%^N|%^p|%^P|%^r|%^R|%^s|%^S|%^t|%^T|%^u|%^U|%^v|%^V|%^w|%^W|%^x|%^X|%^y|%^Y|%^z|%^Z|%^%|%^+|%^Q|%^E|%^f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%#a|%#A|%#b|%#B|%#c|%#C|%#d|%#D|%#e|%#F|%#g|%#G|%#h|%#H|%#I|%#j|%#k|%#l|%#L|%#m|%#M|%#n|%#N|%#p|%#P|%#r|%#R|%#s|%#S|%#t|%#T|%#u|%#U|%#v|%#V|%#w|%#W|%#x|%#X|%#y|%#Y|%#z|%#Z|%#%|%#+|%#Q|%#E|%#f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%5a|%5A|%5b|%5B|%5c|%5C|%5d|%5D|%5e|%5F|%5g|%5G|%5h|%5H|%5I|%5j|%5k|%5l|%5L|%5m|%5M|%5n|%5N|%5p|%5P|%5r|%5R|%5s|%5S|%5t|%5T|%5u|%5U|%5v|%5V|%5w|%5W|%5x|%5X|%5y|%5Y|%5z|%5Z|%5%|%5+|%5Q|%5E|%5f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%10a|%10A|%10b|%10B|%10c|%10C|%10d|%10D|%10e|%10F|%10g|%10G|%10h|%10H|%10I|%10j|%10k|%10l|%10L|%10m|%10M|%10n|%10N|%10p|%10P|%10r|%10R|%10s|%10S|%10t|%10T|%10u|%10U|%10v|%10V|%10w|%10W|%10x|%10X|%10y|%10Y|%10z|%10Z|%10%|%10+|%10Q|%10E|%10f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%05a|%05A|%05b|%05B|%05c|%05C|%05d|%05D|%05e|%05F|%05g|%05G|%05h|%05H|%05I|%05j|%05k|%05l|%05L|%05m|%05M|%05n|%05N|%05p|%05P|%05r|%05R|%05s|%05S|%05t|%05T|%05u|%05U|%05v|%05V|%05w|%05W|%05x|%05X|%05y|%05Y|%05z|%05Z|%05%|%05+|%05Q|%05E|%05f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%_10a|%_10A|%_10b|%_10B|%_10c|%_10C|%_10d|%_10D|%_10e|%_10F|%_10g|%_10G|%_10h|%_10H|%_10I|%_10j|%_10k|%_10l|%_10L|%_10m|%_10M|%_10n|%_10N|%_10p|%_10P|%_10r|%_10R|%_10s|%_10S|%_10t|%_10T|%_10u|%_10U|%_10v|%_10V|%_10w|%_10W|%_10x|%_10X|%_10y|%_10Y|%_10z|%_10Z|%_10%|%_10+|%_10Q|%_10E|%_10f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%-10a|%-10A|%-10b|%-10B|%-10c|%-10C|%-10d|%-10D|%-10e|%-10F|%-10g|%-10G|%-10h|%-10H|%-10I|%-10j|%-10k|%-10l|%-10L|%-10m|%-10M|%-10n|%-10N|%-10p|%-10P|%-10r|%-10R|%-10s|%-10S|%-10t|%-10T|%-10u|%-10U|%-10v|%-10V|%-10w|%-10W|%-10x|%-10X|%-10y|%-10Y|%-10z|%-10Z|%-10%|%-10+|%-10Q|%-10E|%-10f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%^10a|%^10A|%^10b|%^10B|%^10c|%^10C|%^10d|%^10D|%^10e|%^10F|%^10g|%^10G|%^10h|%^10H|%^10I|%^10j|%^10k|%^10l|%^10L|%^10m|%^10M|%^10n|%^10N|%^10p|%^10P|%^10r|%^10R|%^10s|%^10S|%^10t|%^10T|%^10u|%^10U|%^10v|%^10V|%^10w|%^10W|%^10x|%^10X|%^10y|%^10Y|%^10z|%^10Z|%^10%|%^10+|%^10Q|%^10E|%^10f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%#10a|%#10A|%#10b|%#10B|%#10c|%#10C|%#10d|%#10D|%#10e|%#10F|%#10g|%#10G|%#10h|%#10H|%#10I|%#10j|%#10k|%#10l|%#10L|%#10m|%#10M|%#10n|%#10N|%#10p|%#10P|%#10r|%#10R|%#10s|%#10S|%#10t|%#10T|%#10u|%#10U|%#10v|%#10V|%#10w|%#10W|%#10x|%#10X|%#10y|%#10Y|%#10z|%#10Z|%#10%|%#10+|%#10Q|%#10E|%#10f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%010a|%010A|%010b|%010B|%010c|%010C|%010d|%010D|%010e|%010F|%010g|%010G|%010h|%010H|%010I|%010j|%010k|%010l|%010L|%010m|%010M|%010n|%010N|%010p|%010P|%010r|%010R|%010s|%010S|%010t|%010T|%010u|%010U|%010v|%010V|%010w|%010W|%010x|%010X|%010y|%010Y|%010z|%010Z|%010%|%010+|%010Q|%010E|%010f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%^#a|%^#A|%^#b|%^#B|%^#c|%^#C|%^#d|%^#D|%^#e|%^#F|%^#g|%^#G|%^#h|%^#H|%^#I|%^#j|%^#k|%^#l|%^#L|%^#m|%^#M|%^#n|%^#N|%^#p|%^#P|%^#r|%^#R|%^#s|%^#S|%^#t|%^#T|%^#u|%^#U|%^#v|%^#V|%^#w|%^#W|%^#x|%^#X|%^#y|%^#Y|%^#z|%^#Z|%^#%|%^#+|%^#Q|%^#E|%^#f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%-^a|%-^A|%-^b|%-^B|%-^c|%-^C|%-^d|%-^D|%-^e|%-^F|%-^g|%-^G|%-^h|%-^H|%-^I|%-^j|%-^k|%-^l|%-^L|%-^m|%-^M|%-^n|%-^N|%-^p|%-^P|%-^r|%-^R|%-^s|%-^S|%-^t|%-^T|%-^u|%-^U|%-^v|%-^V|%-^w|%-^W|%-^x|%-^X|%-^y|%-^Y|%-^z|%-^Z|%-^%|%-^+|%-^Q|%-^E|%-^f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%5-a|%5-A|%5-b|%5-B|%5-c|%5-C|%5-d|%5-D|%5-e|%5-F|%5-g|%5-G|%5-h|%5-H|%5-I|%5-j|%5-k|%5-l|%5-L|%5-m|%5-M|%5-n|%5-N|%5-p|%5-P|%5-r|%5-R|%5-s|%5-S|%5-t|%5-T|%5-u|%5-U|%5-v|%5-V|%5-w|%5-W|%5-x|%5-X|%5-y|%5-Y|%5-z|%5-Z|%5-%|%5-+|%5-Q|%5-E|%5-f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%10^a|%10^A|%10^b|%10^B|%10^c|%10^C|%10^d|%10^D|%10^e|%10^F|%10^g|%10^G|%10^h|%10^H|%10^I|%10^j|%10^k|%10^l|%10^L|%10^m|%10^M|%10^n|%10^N|%10^p|%10^P|%10^r|%10^R|%10^s|%10^S|%10^t|%10^T|%10^u|%10^U|%10^v|%10^V|%10^w|%10^W|%10^x|%10^X|%10^y|%10^Y|%10^z|%10^Z|%10^%|%10^+|%10^Q|%10^E|%10^f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%3a|%3A|%3b|%3B|%3c|%3C|%3d|%3D|%3e|%3F|%3g|%3G|%3h|%3H|%3I|%3j|%3k|%3l|%3L|%3m|%3M|%3n|%3N|%3p|%3P|%3r|%3R|%3s|%3S|%3t|%3T|%3u|%3U|%3v|%3V|%3w|%3W|%3x|%3X|%3y|%3Y|%3z|%3Z|%3%|%3+|%3Q|%3E|%3f") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%Ea|%EA|%Eb|%EB|%Ec|%EC|%Ed|%ED|%Ee|%EF|%Eg|%EG|%Eh|%EH|%EI|%Ej|%Ek|%El|%EL|%Em|%EM|%En|%EN|%Ep|%EP|%Er|%ER|%Es|%ES|%Et|%ET|%Eu|%EU|%Ev|%EV|%Ew|%EW|%Ex|%EX|%Ey|%EY|%Ez|%EZ|%E%|%E+|%EQ|%EE|%Ef") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%Oa|%OA|%Ob|%OB|%Oc|%OC|%Od|%OD|%Oe|%OF|%Og|%OG|%Oh|%OH|%OI|%Oj|%Ok|%Ol|%OL|%Om|%OM|%On|%ON|%Op|%OP|%Or|%OR|%Os|%OS|%Ot|%OT|%Ou|%OU|%Ov|%OV|%Ow|%OW|%Ox|%OX|%Oy|%OY|%Oz|%OZ|%O%|%O+|%OQ|%OE|%Of") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%:z|%::z|%:::z|%::::z|%10:z|%_10:z|%-:z|%_:z|%010::z|%_12::z|%3:::z|%-z|%_z|%_5z|%:") }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%-").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%:").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%5").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%1000000d x").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%100000000d").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%99999999999d").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%2147483647Y").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%2147483647N").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%2147483647%").size }
t { Time.new(2001,12,31,13,0,9.25,'-01:30').strftime("%10000000c").size }
t { Time.new(2000,7,1,0,0,0).strftime("%a|%A|%b|%B|%c|%C|%d|%D|%e|%F|%g|%G|%h|%H|%I|%j|%k|%l|%L|%m|%M|%n|%N|%p|%P|%r|%R|%s|%S|%t|%T|%u|%U|%v|%V|%w|%W|%x|%X|%y|%Y|%z|%Z|%%|%+|%Q|%E|%f") }
t { Time.new(2000,7,1,0,0,0).strftime("%-a|%-A|%-b|%-B|%-c|%-C|%-d|%-D|%-e|%-F|%-g|%-G|%-h|%-H|%-I|%-j|%-k|%-l|%-L|%-m|%-M|%-n|%-N|%-p|%-P|%-r|%-R|%-s|%-S|%-t|%-T|%-u|%-U|%-v|%-V|%-w|%-W|%-x|%-X|%-y|%-Y|%-z|%-Z|%-%|%-+|%-Q|%-E|%-f") }
t { Time.new(2000,7,1,0,0,0).strftime("%0a|%0A|%0b|%0B|%0c|%0C|%0d|%0D|%0e|%0F|%0g|%0G|%0h|%0H|%0I|%0j|%0k|%0l|%0L|%0m|%0M|%0n|%0N|%0p|%0P|%0r|%0R|%0s|%0S|%0t|%0T|%0u|%0U|%0v|%0V|%0w|%0W|%0x|%0X|%0y|%0Y|%0z|%0Z|%0%|%0+|%0Q|%0E|%0f") }
t { Time.new(2000,7,1,0,0,0).strftime("%_a|%_A|%_b|%_B|%_c|%_C|%_d|%_D|%_e|%_F|%_g|%_G|%_h|%_H|%_I|%_j|%_k|%_l|%_L|%_m|%_M|%_n|%_N|%_p|%_P|%_r|%_R|%_s|%_S|%_t|%_T|%_u|%_U|%_v|%_V|%_w|%_W|%_x|%_X|%_y|%_Y|%_z|%_Z|%_%|%_+|%_Q|%_E|%_f") }
t { Time.new(2000,7,1,0,0,0).strftime("%^a|%^A|%^b|%^B|%^c|%^C|%^d|%^D|%^e|%^F|%^g|%^G|%^h|%^H|%^I|%^j|%^k|%^l|%^L|%^m|%^M|%^n|%^N|%^p|%^P|%^r|%^R|%^s|%^S|%^t|%^T|%^u|%^U|%^v|%^V|%^w|%^W|%^x|%^X|%^y|%^Y|%^z|%^Z|%^%|%^+|%^Q|%^E|%^f") }
t { Time.new(2000,7,1,0,0,0).strftime("%#a|%#A|%#b|%#B|%#c|%#C|%#d|%#D|%#e|%#F|%#g|%#G|%#h|%#H|%#I|%#j|%#k|%#l|%#L|%#m|%#M|%#n|%#N|%#p|%#P|%#r|%#R|%#s|%#S|%#t|%#T|%#u|%#U|%#v|%#V|%#w|%#W|%#x|%#X|%#y|%#Y|%#z|%#Z|%#%|%#+|%#Q|%#E|%#f") }
t { Time.new(2000,7,1,0,0,0).strftime("%5a|%5A|%5b|%5B|%5c|%5C|%5d|%5D|%5e|%5F|%5g|%5G|%5h|%5H|%5I|%5j|%5k|%5l|%5L|%5m|%5M|%5n|%5N|%5p|%5P|%5r|%5R|%5s|%5S|%5t|%5T|%5u|%5U|%5v|%5V|%5w|%5W|%5x|%5X|%5y|%5Y|%5z|%5Z|%5%|%5+|%5Q|%5E|%5f") }
t { Time.new(2000,7,1,0,0,0).strftime("%10a|%10A|%10b|%10B|%10c|%10C|%10d|%10D|%10e|%10F|%10g|%10G|%10h|%10H|%10I|%10j|%10k|%10l|%10L|%10m|%10M|%10n|%10N|%10p|%10P|%10r|%10R|%10s|%10S|%10t|%10T|%10u|%10U|%10v|%10V|%10w|%10W|%10x|%10X|%10y|%10Y|%10z|%10Z|%10%|%10+|%10Q|%10E|%10f") }
t { Time.new(2000,7,1,0,0,0).strftime("%05a|%05A|%05b|%05B|%05c|%05C|%05d|%05D|%05e|%05F|%05g|%05G|%05h|%05H|%05I|%05j|%05k|%05l|%05L|%05m|%05M|%05n|%05N|%05p|%05P|%05r|%05R|%05s|%05S|%05t|%05T|%05u|%05U|%05v|%05V|%05w|%05W|%05x|%05X|%05y|%05Y|%05z|%05Z|%05%|%05+|%05Q|%05E|%05f") }
t { Time.new(2000,7,1,0,0,0).strftime("%_10a|%_10A|%_10b|%_10B|%_10c|%_10C|%_10d|%_10D|%_10e|%_10F|%_10g|%_10G|%_10h|%_10H|%_10I|%_10j|%_10k|%_10l|%_10L|%_10m|%_10M|%_10n|%_10N|%_10p|%_10P|%_10r|%_10R|%_10s|%_10S|%_10t|%_10T|%_10u|%_10U|%_10v|%_10V|%_10w|%_10W|%_10x|%_10X|%_10y|%_10Y|%_10z|%_10Z|%_10%|%_10+|%_10Q|%_10E|%_10f") }
t { Time.new(2000,7,1,0,0,0).strftime("%-10a|%-10A|%-10b|%-10B|%-10c|%-10C|%-10d|%-10D|%-10e|%-10F|%-10g|%-10G|%-10h|%-10H|%-10I|%-10j|%-10k|%-10l|%-10L|%-10m|%-10M|%-10n|%-10N|%-10p|%-10P|%-10r|%-10R|%-10s|%-10S|%-10t|%-10T|%-10u|%-10U|%-10v|%-10V|%-10w|%-10W|%-10x|%-10X|%-10y|%-10Y|%-10z|%-10Z|%-10%|%-10+|%-10Q|%-10E|%-10f") }
t { Time.new(2000,7,1,0,0,0).strftime("%^10a|%^10A|%^10b|%^10B|%^10c|%^10C|%^10d|%^10D|%^10e|%^10F|%^10g|%^10G|%^10h|%^10H|%^10I|%^10j|%^10k|%^10l|%^10L|%^10m|%^10M|%^10n|%^10N|%^10p|%^10P|%^10r|%^10R|%^10s|%^10S|%^10t|%^10T|%^10u|%^10U|%^10v|%^10V|%^10w|%^10W|%^10x|%^10X|%^10y|%^10Y|%^10z|%^10Z|%^10%|%^10+|%^10Q|%^10E|%^10f") }
t { Time.new(2000,7,1,0,0,0).strftime("%#10a|%#10A|%#10b|%#10B|%#10c|%#10C|%#10d|%#10D|%#10e|%#10F|%#10g|%#10G|%#10h|%#10H|%#10I|%#10j|%#10k|%#10l|%#10L|%#10m|%#10M|%#10n|%#10N|%#10p|%#10P|%#10r|%#10R|%#10s|%#10S|%#10t|%#10T|%#10u|%#10U|%#10v|%#10V|%#10w|%#10W|%#10x|%#10X|%#10y|%#10Y|%#10z|%#10Z|%#10%|%#10+|%#10Q|%#10E|%#10f") }
t { Time.new(2000,7,1,0,0,0).strftime("%010a|%010A|%010b|%010B|%010c|%010C|%010d|%010D|%010e|%010F|%010g|%010G|%010h|%010H|%010I|%010j|%010k|%010l|%010L|%010m|%010M|%010n|%010N|%010p|%010P|%010r|%010R|%010s|%010S|%010t|%010T|%010u|%010U|%010v|%010V|%010w|%010W|%010x|%010X|%010y|%010Y|%010z|%010Z|%010%|%010+|%010Q|%010E|%010f") }
t { Time.new(2000,7,1,0,0,0).strftime("%^#a|%^#A|%^#b|%^#B|%^#c|%^#C|%^#d|%^#D|%^#e|%^#F|%^#g|%^#G|%^#h|%^#H|%^#I|%^#j|%^#k|%^#l|%^#L|%^#m|%^#M|%^#n|%^#N|%^#p|%^#P|%^#r|%^#R|%^#s|%^#S|%^#t|%^#T|%^#u|%^#U|%^#v|%^#V|%^#w|%^#W|%^#x|%^#X|%^#y|%^#Y|%^#z|%^#Z|%^#%|%^#+|%^#Q|%^#E|%^#f") }
t { Time.new(2000,7,1,0,0,0).strftime("%-^a|%-^A|%-^b|%-^B|%-^c|%-^C|%-^d|%-^D|%-^e|%-^F|%-^g|%-^G|%-^h|%-^H|%-^I|%-^j|%-^k|%-^l|%-^L|%-^m|%-^M|%-^n|%-^N|%-^p|%-^P|%-^r|%-^R|%-^s|%-^S|%-^t|%-^T|%-^u|%-^U|%-^v|%-^V|%-^w|%-^W|%-^x|%-^X|%-^y|%-^Y|%-^z|%-^Z|%-^%|%-^+|%-^Q|%-^E|%-^f") }
t { Time.new(2000,7,1,0,0,0).strftime("%5-a|%5-A|%5-b|%5-B|%5-c|%5-C|%5-d|%5-D|%5-e|%5-F|%5-g|%5-G|%5-h|%5-H|%5-I|%5-j|%5-k|%5-l|%5-L|%5-m|%5-M|%5-n|%5-N|%5-p|%5-P|%5-r|%5-R|%5-s|%5-S|%5-t|%5-T|%5-u|%5-U|%5-v|%5-V|%5-w|%5-W|%5-x|%5-X|%5-y|%5-Y|%5-z|%5-Z|%5-%|%5-+|%5-Q|%5-E|%5-f") }
t { Time.new(2000,7,1,0,0,0).strftime("%10^a|%10^A|%10^b|%10^B|%10^c|%10^C|%10^d|%10^D|%10^e|%10^F|%10^g|%10^G|%10^h|%10^H|%10^I|%10^j|%10^k|%10^l|%10^L|%10^m|%10^M|%10^n|%10^N|%10^p|%10^P|%10^r|%10^R|%10^s|%10^S|%10^t|%10^T|%10^u|%10^U|%10^v|%10^V|%10^w|%10^W|%10^x|%10^X|%10^y|%10^Y|%10^z|%10^Z|%10^%|%10^+|%10^Q|%10^E|%10^f") }
t { Time.new(2000,7,1,0,0,0).strftime("%3a|%3A|%3b|%3B|%3c|%3C|%3d|%3D|%3e|%3F|%3g|%3G|%3h|%3H|%3I|%3j|%3k|%3l|%3L|%3m|%3M|%3n|%3N|%3p|%3P|%3r|%3R|%3s|%3S|%3t|%3T|%3u|%3U|%3v|%3V|%3w|%3W|%3x|%3X|%3y|%3Y|%3z|%3Z|%3%|%3+|%3Q|%3E|%3f") }
t { Time.new(2000,7,1,0,0,0).strftime("%Ea|%EA|%Eb|%EB|%Ec|%EC|%Ed|%ED|%Ee|%EF|%Eg|%EG|%Eh|%EH|%EI|%Ej|%Ek|%El|%EL|%Em|%EM|%En|%EN|%Ep|%EP|%Er|%ER|%Es|%ES|%Et|%ET|%Eu|%EU|%Ev|%EV|%Ew|%EW|%Ex|%EX|%Ey|%EY|%Ez|%EZ|%E%|%E+|%EQ|%EE|%Ef") }
t { Time.new(2000,7,1,0,0,0).strftime("%Oa|%OA|%Ob|%OB|%Oc|%OC|%Od|%OD|%Oe|%OF|%Og|%OG|%Oh|%OH|%OI|%Oj|%Ok|%Ol|%OL|%Om|%OM|%On|%ON|%Op|%OP|%Or|%OR|%Os|%OS|%Ot|%OT|%Ou|%OU|%Ov|%OV|%Ow|%OW|%Ox|%OX|%Oy|%OY|%Oz|%OZ|%O%|%O+|%OQ|%OE|%Of") }
t { Time.new(2000,7,1,0,0,0).strftime("%:z|%::z|%:::z|%::::z|%10:z|%_10:z|%-:z|%_:z|%010::z|%_12::z|%3:::z|%-z|%_z|%_5z|%:") }
t { Time.new(2000,7,1,0,0,0).strftime("%").size }
t { Time.new(2000,7,1,0,0,0).strftime("%-").size }
t { Time.new(2000,7,1,0,0,0).strftime("%:").size }
t { Time.new(2000,7,1,0,0,0).strftime("%5").size }
t { Time.new(2000,7,1,0,0,0).strftime("%1000000d x").size }
t { Time.new(2000,7,1,0,0,0).strftime("%100000000d").size }
t { Time.new(2000,7,1,0,0,0).strftime("%99999999999d").size }
t { Time.new(2000,7,1,0,0,0).strftime("%2147483647Y").size }
t { Time.new(2000,7,1,0,0,0).strftime("%2147483647N").size }
t { Time.new(2000,7,1,0,0,0).strftime("%2147483647%").size }
t { Time.new(2000,7,1,0,0,0).strftime("%10000000c").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%a|%A|%b|%B|%c|%C|%d|%D|%e|%F|%g|%G|%h|%H|%I|%j|%k|%l|%L|%m|%M|%n|%N|%p|%P|%r|%R|%s|%S|%t|%T|%u|%U|%v|%V|%w|%W|%x|%X|%y|%Y|%z|%Z|%%|%+|%Q|%E|%f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%-a|%-A|%-b|%-B|%-c|%-C|%-d|%-D|%-e|%-F|%-g|%-G|%-h|%-H|%-I|%-j|%-k|%-l|%-L|%-m|%-M|%-n|%-N|%-p|%-P|%-r|%-R|%-s|%-S|%-t|%-T|%-u|%-U|%-v|%-V|%-w|%-W|%-x|%-X|%-y|%-Y|%-z|%-Z|%-%|%-+|%-Q|%-E|%-f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%0a|%0A|%0b|%0B|%0c|%0C|%0d|%0D|%0e|%0F|%0g|%0G|%0h|%0H|%0I|%0j|%0k|%0l|%0L|%0m|%0M|%0n|%0N|%0p|%0P|%0r|%0R|%0s|%0S|%0t|%0T|%0u|%0U|%0v|%0V|%0w|%0W|%0x|%0X|%0y|%0Y|%0z|%0Z|%0%|%0+|%0Q|%0E|%0f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%_a|%_A|%_b|%_B|%_c|%_C|%_d|%_D|%_e|%_F|%_g|%_G|%_h|%_H|%_I|%_j|%_k|%_l|%_L|%_m|%_M|%_n|%_N|%_p|%_P|%_r|%_R|%_s|%_S|%_t|%_T|%_u|%_U|%_v|%_V|%_w|%_W|%_x|%_X|%_y|%_Y|%_z|%_Z|%_%|%_+|%_Q|%_E|%_f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%^a|%^A|%^b|%^B|%^c|%^C|%^d|%^D|%^e|%^F|%^g|%^G|%^h|%^H|%^I|%^j|%^k|%^l|%^L|%^m|%^M|%^n|%^N|%^p|%^P|%^r|%^R|%^s|%^S|%^t|%^T|%^u|%^U|%^v|%^V|%^w|%^W|%^x|%^X|%^y|%^Y|%^z|%^Z|%^%|%^+|%^Q|%^E|%^f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%#a|%#A|%#b|%#B|%#c|%#C|%#d|%#D|%#e|%#F|%#g|%#G|%#h|%#H|%#I|%#j|%#k|%#l|%#L|%#m|%#M|%#n|%#N|%#p|%#P|%#r|%#R|%#s|%#S|%#t|%#T|%#u|%#U|%#v|%#V|%#w|%#W|%#x|%#X|%#y|%#Y|%#z|%#Z|%#%|%#+|%#Q|%#E|%#f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%5a|%5A|%5b|%5B|%5c|%5C|%5d|%5D|%5e|%5F|%5g|%5G|%5h|%5H|%5I|%5j|%5k|%5l|%5L|%5m|%5M|%5n|%5N|%5p|%5P|%5r|%5R|%5s|%5S|%5t|%5T|%5u|%5U|%5v|%5V|%5w|%5W|%5x|%5X|%5y|%5Y|%5z|%5Z|%5%|%5+|%5Q|%5E|%5f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%10a|%10A|%10b|%10B|%10c|%10C|%10d|%10D|%10e|%10F|%10g|%10G|%10h|%10H|%10I|%10j|%10k|%10l|%10L|%10m|%10M|%10n|%10N|%10p|%10P|%10r|%10R|%10s|%10S|%10t|%10T|%10u|%10U|%10v|%10V|%10w|%10W|%10x|%10X|%10y|%10Y|%10z|%10Z|%10%|%10+|%10Q|%10E|%10f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%05a|%05A|%05b|%05B|%05c|%05C|%05d|%05D|%05e|%05F|%05g|%05G|%05h|%05H|%05I|%05j|%05k|%05l|%05L|%05m|%05M|%05n|%05N|%05p|%05P|%05r|%05R|%05s|%05S|%05t|%05T|%05u|%05U|%05v|%05V|%05w|%05W|%05x|%05X|%05y|%05Y|%05z|%05Z|%05%|%05+|%05Q|%05E|%05f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%_10a|%_10A|%_10b|%_10B|%_10c|%_10C|%_10d|%_10D|%_10e|%_10F|%_10g|%_10G|%_10h|%_10H|%_10I|%_10j|%_10k|%_10l|%_10L|%_10m|%_10M|%_10n|%_10N|%_10p|%_10P|%_10r|%_10R|%_10s|%_10S|%_10t|%_10T|%_10u|%_10U|%_10v|%_10V|%_10w|%_10W|%_10x|%_10X|%_10y|%_10Y|%_10z|%_10Z|%_10%|%_10+|%_10Q|%_10E|%_10f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%-10a|%-10A|%-10b|%-10B|%-10c|%-10C|%-10d|%-10D|%-10e|%-10F|%-10g|%-10G|%-10h|%-10H|%-10I|%-10j|%-10k|%-10l|%-10L|%-10m|%-10M|%-10n|%-10N|%-10p|%-10P|%-10r|%-10R|%-10s|%-10S|%-10t|%-10T|%-10u|%-10U|%-10v|%-10V|%-10w|%-10W|%-10x|%-10X|%-10y|%-10Y|%-10z|%-10Z|%-10%|%-10+|%-10Q|%-10E|%-10f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%^10a|%^10A|%^10b|%^10B|%^10c|%^10C|%^10d|%^10D|%^10e|%^10F|%^10g|%^10G|%^10h|%^10H|%^10I|%^10j|%^10k|%^10l|%^10L|%^10m|%^10M|%^10n|%^10N|%^10p|%^10P|%^10r|%^10R|%^10s|%^10S|%^10t|%^10T|%^10u|%^10U|%^10v|%^10V|%^10w|%^10W|%^10x|%^10X|%^10y|%^10Y|%^10z|%^10Z|%^10%|%^10+|%^10Q|%^10E|%^10f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%#10a|%#10A|%#10b|%#10B|%#10c|%#10C|%#10d|%#10D|%#10e|%#10F|%#10g|%#10G|%#10h|%#10H|%#10I|%#10j|%#10k|%#10l|%#10L|%#10m|%#10M|%#10n|%#10N|%#10p|%#10P|%#10r|%#10R|%#10s|%#10S|%#10t|%#10T|%#10u|%#10U|%#10v|%#10V|%#10w|%#10W|%#10x|%#10X|%#10y|%#10Y|%#10z|%#10Z|%#10%|%#10+|%#10Q|%#10E|%#10f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%010a|%010A|%010b|%010B|%010c|%010C|%010d|%010D|%010e|%010F|%010g|%010G|%010h|%010H|%010I|%010j|%010k|%010l|%010L|%010m|%010M|%010n|%010N|%010p|%010P|%010r|%010R|%010s|%010S|%010t|%010T|%010u|%010U|%010v|%010V|%010w|%010W|%010x|%010X|%010y|%010Y|%010z|%010Z|%010%|%010+|%010Q|%010E|%010f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%^#a|%^#A|%^#b|%^#B|%^#c|%^#C|%^#d|%^#D|%^#e|%^#F|%^#g|%^#G|%^#h|%^#H|%^#I|%^#j|%^#k|%^#l|%^#L|%^#m|%^#M|%^#n|%^#N|%^#p|%^#P|%^#r|%^#R|%^#s|%^#S|%^#t|%^#T|%^#u|%^#U|%^#v|%^#V|%^#w|%^#W|%^#x|%^#X|%^#y|%^#Y|%^#z|%^#Z|%^#%|%^#+|%^#Q|%^#E|%^#f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%-^a|%-^A|%-^b|%-^B|%-^c|%-^C|%-^d|%-^D|%-^e|%-^F|%-^g|%-^G|%-^h|%-^H|%-^I|%-^j|%-^k|%-^l|%-^L|%-^m|%-^M|%-^n|%-^N|%-^p|%-^P|%-^r|%-^R|%-^s|%-^S|%-^t|%-^T|%-^u|%-^U|%-^v|%-^V|%-^w|%-^W|%-^x|%-^X|%-^y|%-^Y|%-^z|%-^Z|%-^%|%-^+|%-^Q|%-^E|%-^f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%5-a|%5-A|%5-b|%5-B|%5-c|%5-C|%5-d|%5-D|%5-e|%5-F|%5-g|%5-G|%5-h|%5-H|%5-I|%5-j|%5-k|%5-l|%5-L|%5-m|%5-M|%5-n|%5-N|%5-p|%5-P|%5-r|%5-R|%5-s|%5-S|%5-t|%5-T|%5-u|%5-U|%5-v|%5-V|%5-w|%5-W|%5-x|%5-X|%5-y|%5-Y|%5-z|%5-Z|%5-%|%5-+|%5-Q|%5-E|%5-f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%10^a|%10^A|%10^b|%10^B|%10^c|%10^C|%10^d|%10^D|%10^e|%10^F|%10^g|%10^G|%10^h|%10^H|%10^I|%10^j|%10^k|%10^l|%10^L|%10^m|%10^M|%10^n|%10^N|%10^p|%10^P|%10^r|%10^R|%10^s|%10^S|%10^t|%10^T|%10^u|%10^U|%10^v|%10^V|%10^w|%10^W|%10^x|%10^X|%10^y|%10^Y|%10^z|%10^Z|%10^%|%10^+|%10^Q|%10^E|%10^f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%3a|%3A|%3b|%3B|%3c|%3C|%3d|%3D|%3e|%3F|%3g|%3G|%3h|%3H|%3I|%3j|%3k|%3l|%3L|%3m|%3M|%3n|%3N|%3p|%3P|%3r|%3R|%3s|%3S|%3t|%3T|%3u|%3U|%3v|%3V|%3w|%3W|%3x|%3X|%3y|%3Y|%3z|%3Z|%3%|%3+|%3Q|%3E|%3f") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%Ea|%EA|%Eb|%EB|%Ec|%EC|%Ed|%ED|%Ee|%EF|%Eg|%EG|%Eh|%EH|%EI|%Ej|%Ek|%El|%EL|%Em|%EM|%En|%EN|%Ep|%EP|%Er|%ER|%Es|%ES|%Et|%ET|%Eu|%EU|%Ev|%EV|%Ew|%EW|%Ex|%EX|%Ey|%EY|%Ez|%EZ|%E%|%E+|%EQ|%EE|%Ef") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%Oa|%OA|%Ob|%OB|%Oc|%OC|%Od|%OD|%Oe|%OF|%Og|%OG|%Oh|%OH|%OI|%Oj|%Ok|%Ol|%OL|%Om|%OM|%On|%ON|%Op|%OP|%Or|%OR|%Os|%OS|%Ot|%OT|%Ou|%OU|%Ov|%OV|%Ow|%OW|%Ox|%OX|%Oy|%OY|%Oz|%OZ|%O%|%O+|%OQ|%OE|%Of") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%:z|%::z|%:::z|%::::z|%10:z|%_10:z|%-:z|%_:z|%010::z|%_12::z|%3:::z|%-z|%_z|%_5z|%:") }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%-").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%:").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%5").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%1000000d x").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%100000000d").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%99999999999d").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%2147483647Y").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%2147483647N").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%2147483647%").size }
t { Time.new(-5,3,4,0,1,2,'+00:00:07').strftime("%10000000c").size }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(1996,1,d), Time.utc(1996,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(1997,1,d), Time.utc(1997,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(1998,1,d), Time.utc(1998,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(1999,1,d), Time.utc(1999,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2000,1,d), Time.utc(2000,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2001,1,d), Time.utc(2001,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2002,1,d), Time.utc(2002,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2003,1,d), Time.utc(2003,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2004,1,d), Time.utc(2004,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2005,1,d), Time.utc(2005,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2006,1,d), Time.utc(2006,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2007,1,d), Time.utc(2007,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2008,1,d), Time.utc(2008,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2009,1,d), Time.utc(2009,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2010,1,d), Time.utc(2010,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2011,1,d), Time.utc(2011,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2012,1,d), Time.utc(2012,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2013,1,d), Time.utc(2013,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2014,1,d), Time.utc(2014,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2015,1,d), Time.utc(2015,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2016,1,d), Time.utc(2016,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2017,1,d), Time.utc(2017,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2018,1,d), Time.utc(2018,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2019,1,d), Time.utc(2019,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2020,1,d), Time.utc(2020,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2021,1,d), Time.utc(2021,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2022,1,d), Time.utc(2022,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { [1,2,3,4,28,29,30,31].map { |d| [Time.utc(2023,1,d), Time.utc(2023,12,d)].map { |t| t.strftime("%G %g %V %U %W %u %w %j") } } }
t { ENV["TZ"] = "Asia/Tokyo"; [Time.at(0).hour, (ENV["TZ"] = "America/New_York"; Time.at(0).hour), (ENV["TZ"] = nil; Time.at(0).utc.hour)] }
t { ENV["TZ"] = "Asia/Tokyo"; t = Time.at(0); ENV["TZ"] = "UTC"; [t.hour, t.zone, t.dup.localtime.hour, Time.at(0).zone] }
t { ENV["TZ"] = "Europe/London"; [Time.new(2024, 3, 31, 1, 30), Time.new(2024, 10, 27, 1, 30), Time.new(2024, 10, 27, 1, 30).dst?, Time.local(2024, 7, 1).zone] }
t { ENV["TZ"] = "Europe/London"; Time.local(0, 30, 1, 27, 10, 2024, nil, nil, false, nil).to_s }
t { ENV["TZ"] = "Europe/London"; Time.local(0, 30, 1, 27, 10, 2024, nil, nil, true, nil).to_s }
t { ENV["TZ"] = "America/New_York"; (0..11).map { |m| Time.new(2024, m + 1, 10, 2, 30).utc_offset } }
t { ENV["TZ"] = "America/New_York"; Time.new(1883, 11, 18, 12, 0).utc.to_s }
t { ENV["TZ"] = "Asia/Kolkata"; Time.new(1941, 10, 1).to_s + Time.new(2050, 1, 1).to_s }
t { ENV["TZ"] = "EST5EDT,M3.2.0,M11.1.0"; Time.new(2024, 7, 1).strftime("%Z %z %::z") }
t { ENV["TZ"] = "Nowhere/Land"; Time.at(0).zone }
t { class Zo; def initialize(o, n = "ZZ") = (@o, @n = o, n); def utc_to_local(t) = t + @o; def local_to_utc(t) = t - @o; def name = "Zone/#{@n}"; def abbr(t) = @n; def dst?(t) = t.month > 6; def to_s = "Zo"; end; t = Time.at(0, in: Zo.new(3600)); [t.to_s, t.hour, t.utc_offset, t.zone.class, t.dst?, t.strftime("%Z %z"), t.inspect] }
t { t = Time.new(2024, 8, 1, 12, 30, 5.5r, Zo.new(-7200)); [t.to_i, t.inspect, t.dst?, t.zone.name, (t + 86400).to_s, (t + 1).zone.class, t.round.inspect, t.getutc.to_s] }
t { t = Time.new(2024, 8, 1, 12, 30, 5, in: Zo.new(5400, "HH")); [t.to_a[0, 9], t.utc?, t == t.getutc, t.localtime("+01:00").to_s] }
t { class Zi; def utc_to_local(t) = t.to_i + 60; def local_to_utc(t) = t.to_i - 60; end; [Time.at(5, in: Zi.new).to_s, Time.new(2000, 1, 1, 0, 0, 0, Zi.new).to_i, Time.at(5, in: Zi.new).inspect] }
t { Tms = Struct.new(:year, :mon, :mday, :hour, :min, :sec, :to_i); class Zs; def utc_to_local(t) = Tms.new(t.year, t.mon, t.mday, t.hour + 1, t.min, t.sec, t.to_i + 3600); def local_to_utc(t) = t.to_i - 3600; end; [Time.at(5, in: Zs.new).to_s, Time.at(5, in: Zs.new).utc_offset, Time.new(2000, 1, 1, in: Zs.new).to_i] }
t { class Zb; def utc_to_local(t) = nil; end; Time.at(5, in: Zb.new) }
t { class Zc; def local_to_utc(t) = t; end; Time.at(5, in: Zc.new) }
t { class Zc; def local_to_utc(t) = t; end; Time.new(2000, 1, 1, 0, 0, 0, Zc.new) }
t { class Zt; def utc_to_local(t) = [t.class, t.to_s, t.inspect, t.year, t.wday].tap { |x| raise x.inspect }; end; Time.at(5, in: Zt.new) }
t { class Zt; def utc_to_local(t) = [t.class, t.to_time.class, t.utc.to_s, (t + 1).class, t.zone, t.yday, t.sec, t.nsec, t.subsec].tap { |x| raise x.inspect }; end; Time.at(5.5, in: Zt.new) }
t { class Zu; def utc_to_local(t) = raise([t.sec, t.to_i, t.to_r, (t - 1).to_i, t.hour, t.isdst].inspect); end; Time.at(5.5, in: Zu.new) }
t { def Time.find_timezone(n) = n == "Made/Up" ? Zo.new(1800, "MU") : nil; t = Time.new(2000, 1, 1, 0, 0, 0, "Made/Up"); [t.to_s, t.zone.class, Time.at(0, in: "Made/Up").to_s, (Time.at(0, in: "Not") rescue $!.message)] }
t { class Tsub < Time; end; [Tsub.now.class, Tsub.at(0).class, (Tsub.at(0) + 1).class, Tsub.at(0).utc.class, Tsub.new(2000).class, Tsub.at(0).round.class, Tsub.at(0).getlocal.class, Tsub.at(0).dup.class] }
t { Time::Tm }
t { Time.const_get(:tm) }
t { t = Time.at(0).utc; def t.x = 1; [t.dup.respond_to?(:x), t.clone.x] }
t { Time.at(0).freeze.localtime }
t { Time.at(0).utc.freeze.utc }
t { Time.at(0).freeze.gmtime }

t { [Time.utc(2000), Time.gm(2000, 2, 29, 23, 59, 59), Time.utc(2001, 2, 29), Time.utc(2000, 1, 31, 24), Time.utc(2000, nil, 3, nil, 5), Time.utc(1699, 12, 31), Time.utc(1700), Time.utc(2100, 12, 31, 23, 59, 59), Time.utc(2101), (Time.utc(2000, 13) rescue $!), (Time.utc(2000, 1, 1, 1, 60) rescue $!), Time.utc(2000, 1, 1, 1, 1, 60), (Time.utc rescue $!), (Time.utc(nil) rescue $!), Time.utc("2000", "3")] }
t { [Time.utc(2000).wday, Time.utc(2000).zone, Time.utc(2000).utc_offset, Time.utc(2000).utc?, Time.utc(2000).inspect, Class.new(Time).utc(2000).class.superclass, Time.method(:utc).arity, Time.method(:gm).arity, Time.method(:local).arity, Time.utc(2000).instance_variables, Time.utc(2000) == Time.gm(2000)] }
t { ENV["TZ"] = "Europe/London"; [Time.local(2000, 7), Time.mktime(2000, 1), Time.local(2024, 3, 31, 1, 30), Time.local(2024, 10, 27, 1, 30), Time.local(1968, 10, 27, 0), Time.new(2024, 3, 31, 1, 30), Time.new(2024, 10, 27, 1, 30), Time.new(2000), Time.new(1800, 1, 1), Time.new(2000, 2, 30), Time.new(2000, 1, 1, 24), Time.local(2000, 7).zone, Time.new(2000, 7).dst?, Time.new(2000, 7).yday] }
t { ENV["TZ"] = "America/New_York"; [Time.local(2000, 7), Time.new(2024, 3, 10, 2, 30), Time.new(2024, 11, 3, 1, 30), Time.local(2024, 11, 3, 1, 30).utc, (Time.new(2000).send(:initialize, 2001) rescue $!), (Time.new(2000).freeze.send(:initialize, 2001) rescue $!.class), Class.new(Time) { def initialize(*) = super(2001, 2, 3) }.new(5), Time.allocate.send(:initialize, 2003)] }
t { ["-01:00\0", "\0", "é\0", "-01:00".encode("UTF-16LE"), "漢字".encode("UTF-16BE"), "".encode("UTF-16LE"), "é"].map { |s| [->{ Time.now.getlocal(s) }, ->{Time.new(2000,1,1,0,0,0,s)}, ->{Time.at(0, in: s)}, ->{Time.now.localtime(s)}, ->{Time.now(in: s)}, ->{ Time.new("2000-01-01 00:00:00", in: s)}].map {|f| begin; f.call; :ok; rescue => e; [e.class, e.message]; end } } }
t { [Time.allocate.send(:initialize).class, Time.allocate.send(:initialize, in: "+01:00").class, Time.allocate.send(:initialize, 2003,1,1,1,1,1,"+01:00").class, Time.allocate.send(:initialize, 2003).class, Time.allocate.send(:initialize, "2003-01-01 00:00:00", in: "UTC").class] }
t { ENV["TZ"] = "right/UTC"; [Time.utc(1972, 6, 30, 23, 59, 60).to_a, Time.utc(1972, 6, 30, 23, 59, 60).to_i, Time.utc(1972, 7, 1).to_i, Time.utc(1970).to_i, Time.utc(2000).to_i, Time.utc(2016, 12, 31, 23, 59, 60).inspect, Time.utc(2017).to_i, Time.utc(2100).to_i, Time.at(4102444827).utc, Time.at(1483228826).utc, Time.at(1483228826).utc.sec, Time.utc(2000, 1, 1, 0, 0, 60), Time.at(-5).utc] }
t { ENV["TZ"] = "right/Asia/Tokyo"; [Time.utc(2016, 12, 31, 23, 59, 60).localtime.to_s, Time.utc(2016, 12, 31, 23, 59, 60).getlocal("+05:30").to_s, Time.new(2017, 1, 1, 8, 59, 60).to_i, Time.local(2017).to_i, Time.new(2017, 1, 1, 0, 0, 0, "+01:00").to_i, Marshal.dump(Time.utc(2017)), Marshal.load(Marshal.dump(Time.utc(2017))) == Time.utc(2017), (Time.utc(2016, 12, 31, 23, 59, 60) + 1).to_s, Time.at(1483228826, in: "-02:00").to_s, Time.utc(2017).strftime("%s")] }
t { ENV["TZ"] = "UTC"; [Time.utc(1972, 6, 30, 23, 59, 60).to_a, Time.utc(2017).to_i, Time.at(1483228826).utc] }
