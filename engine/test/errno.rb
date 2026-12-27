def show(e) = puts("#{e.class} #{e.errno.inspect} #{e.message}")
show Errno::ENOENT.new
show Errno::ENOENT.new("a")
show Errno::ENOENT.new("a", "here")
show SystemCallError.new("m", 2)
show SystemCallError.new(2)
show SystemCallError.new("m", 2, "at")
show SystemCallError.new(nil)
show SystemCallError.new("only")
show SystemCallError.new("x", 2.9)
show SystemCallError.new(nil, 99999)
show Errno::EAGAIN.new
begin
  raise Errno::EPIPE, "pipe"
rescue SystemCallError => e
  show e
end
begin
  raise Errno::EPIPE
rescue Errno::ENOENT, Errno::EPIPE => e
  show e
end
class Mine < Errno::EACCES; end
show Mine.new("hello")
p Errno::EACCES === Mine.new, SystemCallError === Errno::EACCES.new, Errno::EACCES === 1, Errno::EACCES === SystemCallError.new(13)
p Errno::EWOULDBLOCK == Errno::EAGAIN, Errno::EDOOFUS, Errno::NOERROR::Errno, Errno::EIO::Errno
p Errno.constants.size, Errno::EIO.superclass, Errno::EIO.name
%w[one two].each { |s| show Errno::EINVAL.new(s) }
begin SystemCallError.new; rescue ArgumentError => e; puts e.message; end
begin Errno::EIO.new(1, 2, 3); rescue ArgumentError => e; puts e.message; end
begin SystemCallError.new(:a, 1); rescue TypeError => e; puts e.message; end
begin SystemCallError.new("a", "b"); rescue TypeError => e; puts e.message; end
p Errno::EIO.new("x") == Errno::EIO.new("x"), Errno::EIO.new.dup.errno
