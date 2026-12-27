require "tempfile" unless $__built_in
D="/tmp/bor-cs-#{$$}"; Dir.mkdir D; at_exit{Dir.children(D).each{File.unlink("#{D}/#{_1}")}; Dir.rmdir D}
def t(n=nil); print n, " " if n; p yield; rescue Exception; puts "#{$!.class}: #{$!.message.gsub(/\d{4,}/,"N")}"; end
A="#{D}/a"; B="#{D}/b"; File.write(A,"hello world\n"*3)
t(1){[IO.copy_stream(A,B),File.read(B)]}; t(2){[IO.copy_stream(A,B,5),File.read(B)]}; t(3){[IO.copy_stream(A,B,5,6),File.read(B)]}; t(4){IO.copy_stream(A,B,nil,30)}
t(5){File.open(A){|f| f.gets; File.open(B,"w"){|g| g.write "x"; n=IO.copy_stream(f,g); g.write "y"; [n,f.pos,g.binmode?,g.external_encoding]}}}; t(6){File.read(B)}
t(7){File.open(A){|f| f.gets; f.gets(3); File.open(B,"w"){|g| [IO.copy_stream(f,g,4), f.pos, f.gets]}}}
t(8){r,w=IO.pipe; IO.copy_stream(A,w); w.close; r.read}
t(9){r,w=IO.pipe; w<<"abc"; w.close; [IO.copy_stream(r,B),File.read(B)]}
t(10){IO.copy_stream(A,"/nope/x")}; t(11){IO.copy_stream("/nope",B)}; t(12){IO.copy_stream(A,B,-1)}; t(13){IO.copy_stream(A,B,3,-1)};t(14){IO.copy_stream(A,B,"x")}
class S; def initialize(s)=@s=s; def readpartial(n,b); raise EOFError if @s.empty?; b.replace @s.slice!(0,n); b end; end
class W; attr_reader :o; def initialize = @o=+""; def write(s); @o << s; s.bytesize end; end
class Rd; def initialize(s)=@s=s; def read(n,b); return nil if @s.empty?; b.replace @s.slice!(0,n); end; end
t(15){w=W.new;[IO.copy_stream(S.new(+"abcdef"),w),w.o]}; t(16){w=W.new;[IO.copy_stream(S.new(+"abcdef"),w,3),w.o]}; t(17){w=W.new;[IO.copy_stream(A,w),w.o.size]}; t(18){w=W.new;[IO.copy_stream(Rd.new(+"abc"),w),w.o]}
t(19){IO.copy_stream(S.new(+"a"),W.new,1,1)}; t(20){IO.copy_stream(A,W.new,3,4)}; t(21){IO.copy_stream(1,2)}; t(22){IO.copy_stream(A)}
t(23){IO.copy_stream(File.open(B,"w"),W.new)}; t(24){IO.copy_stream(A,File.open(A))}; t(25){f=File.open(A);f.close;IO.copy_stream(f,B)}
t(26){r,w=IO.pipe; th=Thread.new{r.read.size}; File.write(A,"x"*300_000); n=IO.copy_stream(A,w); w.close; [n,th.value]}
t(27){r,w=IO.pipe; r2,w2=IO.pipe; th=Thread.new{r2.read.size}; Thread.new{w<<"y"*200_000;w.close}; n=IO.copy_stream(r,w2);w2.close;[n,th.value]}
t(28){f=File.open(A); f.seek 299_990; w=W.new; [IO.copy_stream(f,w),f.pos]}
t(29){o=Object.new; def o.to_path = A; IO.copy_stream(o,B)}; t(30){IO.copy_stream(A,B,2.7)}; t(31){IO.copy_stream(A,B,0)}; t(32){File.size(B)}
