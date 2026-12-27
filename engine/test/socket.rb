# Sockets, what they show and what they raise. No name of the network is asked for.
p defined?(Socket)
require "socket"
require "tmpdir"
def t(all = false)
  v = yield
  p v
rescue Exception => e
  puts "#{e.class}: #{e.message}#{e.backtrace.first(5) if all}"
end
def np(s) = s.inspect.gsub(/fd \d+/, "fd N").gsub(/127\.0\.0\.1, \d+/, "127.0.0.1, P").gsub(/:\d{4,5}\b/, ":P")
a, b = UNIXSocket.pair
t { [np(a), a.external_encoding, a.internal_encoding, a.sync, a.binmode?, a.close_on_exec?, a.do_not_reverse_lookup, a.path, a.addr, a.peeraddr] }
t { a.write("hello"); [b.recv(3), b.recvfrom(10), b.recv_nonblock(1, exception: false)] }
t { b.recv_nonblock(1) }
t { b.read_nonblock(1) }
t { b.read_nonblock(1, exception: false) }
t { a << "line\nrest"; [b.gets, b.recv(2)] }
t { [b.read(4)] }
t { a.puts "x"; a.close_write; [b.read, b.recv(1), b.eof?] }
t { b.write "back"; b.close; a.read }
t { a.close; a.closed? }
t { a.recv(1) }
t { a.send("x", 0) }
s = TCPServer.new("127.0.0.1", 0)
port = s.addr[1]
t { [np(s), s.addr(:hostname).size, s.addr(true)[2] == s.addr(:hostname)[2], np(s.local_address), s.local_address.to_s.encoding] }
t { s.addr(:foo) }
t { s.addr("x") }
t { s.accept_nonblock }
t { s.accept_nonblock(exception: false) }
c = TCPSocket.new("127.0.0.1", port)
d = s.accept
t { [np(c), np(d), c.peeraddr[1] == port, d.peeraddr[1] == c.addr[1], c.remote_address.ip_port == port, np(c.connect_address)] }
t { c.puts "one", "two"; [d.gets, d.readline, d.write_nonblock("abc"), c.readpartial(10)] }
th = Thread.new { d.gets }
sleep 0.05
c.puts "late"
t { th.value }
t { c.send("oob", Socket::MSG_OOB) }
t { c.setsockopt(:TCP, :NODELAY, true); [c.getsockopt(:TCP, :NODELAY), c.getsockopt(:TCP, :NODELAY).bool, c.getsockopt(:TCP, :NODELAY).int] }
t { c.setsockopt(Socket::Option.linger(true, 5)); [c.getsockopt(:SOCKET, :LINGER), c.getsockopt(:SOCKET, :LINGER).linger] }
t { c.setsockopt(:SOCKET, :KEEPALIVE) }
t { c.setsockopt(:SOCKET, :KEEPALIVE, nil) }
t { c.setsockopt(:SOCKET, :KEEPALIVE, "a") }
t { c.getsockopt(:TCP, :INFO).inspect.gsub(/\d+(\.\d+)?/, "N").sub(/ \(N bytes too long\)/, "") }
t { c.getsockopt(:SOCKET, :ERROR) }
t { c.getsockopt(:IP, :TTL) }
t { c.getsockopt(:SOCKET, :RCVTIMEO) }
t { c.getsockopt(:SOCKET, :FOO) }
t { c.getsockopt(:FOO, :FOO) }
t { c.getsockopt("SOL_SOCKET", "SO_TYPE") }
t { c.shutdown(:WR); d.read }
t { c.shutdown("x") }
t { c.shutdown(9) }
t { c.close; c.close; c.addr }
t { d.close }
t { TCPSocket.new("127.0.0.1", 1) }
t { TCPSocket.new("127.0.0.1\n", 1) }
t { TCPSocket.new("127.0.0.1", "nope") }
t { TCPSocket.new("127.0.0.1", port, foo: 1) }
t { TCPSocket.new("127.0.0.1") }
t { TCPSocket.new("127.0.0.1", port, "127.0.0.1", 0).tap { s.accept.close }.close }
t { TCPSocket.new("127.0.0.1", port, "192.0.2.1", 0) }
t { TCPSocket.new("127.0.0.1", port, connect_timeout: 1).tap { s.accept.close }.close }
t { TCPSocket.open("127.0.0.1", port) { |x| s.accept.close; x.closed? } }
t { s.listen(5) }
t { s.close; s.accept }
t { TCPServer.new("127.0.0.1", "nope") }
t { UNIXSocket.new("/nope") }
t { UNIXServer.new("/nope/x") }
t { UNIXSocket.new("a" * 200) }
Dir.mktmpdir do |dir|
  path = "#{dir}/s"
  u = UNIXServer.new(path)
  t { [u.path == path, u.addr == ["AF_UNIX", path], File.socket?(path), np(u) == "#<UNIXServer:#{path}>"] }
  t { x = UNIXSocket.new(path); y = u.accept; r = [x.path, x.peeraddr[1] == path, y.addr[1] == path, y.peeraddr]; x.close; y.close; r }
  t { u.accept_nonblock(exception: false) }
  t { begin UNIXServer.new(path); rescue => e; e.message.sub(dir, "DIR"); end }
  u.close
  File.unlink(path)
  t { Socket.unix_server_socket(path) { |q| Thread.new { Socket.unix(path) { |z| z.write "hi" } }; w, ad = q.accept; [w.read, np(ad), w.close] } }
  t { File.exist?(path) }
end
x, y = UNIXSocket.pair
File.open("/etc/hostname") do |f|
  t { x.send_io(f); g = y.recv_io; r = [g.class, g.read == File.read("/etc/hostname")]; g.close; r }
  t { x.send_io(f); g = y.recv_io(File, "r"); r = [g.class, g.read == File.read("/etc/hostname")]; g.close; r }
  t { x.send_io("a") }
  t { x.sendmsg("msg", 0, nil, [:SOCKET, :RIGHTS, [f.fileno].pack("i")]); m, ad, fl, ct = y.recvmsg(scm_rights: true); [m, ad, fl, ct.unix_rights.size, ct.unix_rights[0].class, ct.cmsg_is?(:SOCKET, :RIGHTS), ct.family, ct.level, ct.type] }
  t { x.sendmsg("msg", 0, nil, Socket::AncillaryData.unix_rights(f)); m, ad, fl, ct = y.recvmsg; [m, ct.unix_rights] }
  t { x.sendmsg("m", 0, nil, 5) }
  t { x.sendmsg("m", 0, nil, [1, 2]) }
end
t { y.recvmsg_nonblock }
t { y.recvmsg_nonblock(exception: false) }
t { x.sendmsg_nonblock("a"); y.recvmsg(1, 0, 0) }
t { x.getpeereid == [Process.euid, Process.egid] }
t { x.getsockopt(:SOCKET, :PEERCRED).inspect == "#<Socket::Option: UNIX SOCKET PEERCRED pid=#{$$} euid=#{Process.euid} egid=#{Process.egid} (ucred)>" }
u = UDPSocket.new
v = UDPSocket.new
u.bind("127.0.0.1", 0)
port = u.addr[1]
t { [np(u), v.send("one", 0, "127.0.0.1", port), v.connect("127.0.0.1", port), v.send("two", 0)] }
t { m, from = u.recvfrom(10); [m, from[0], from[1] == v.addr[1], from[2, 2]] }
t { m, from = u.recvfrom_nonblock(10); [m, from.size] }
t { u.recvfrom_nonblock(10) }
t { u.recvfrom_nonblock(10, exception: false) }
t { v.send("", 0); u.recv(10) }
t { v.send("a" * 100000, 0) }
t { UDPSocket.new.send("a", 0) }
t { UDPSocket.new.send("a", 0, "127.0.0.1", 0) }
t { UDPSocket.new(:INET6).addr[0] }
t { UDPSocket.new(:FOO) }
t { v.send("big" * 100, 0); buf = +"keep"; [u.recv(5, 0, buf), buf, buf.encoding] }
t { v.send("grow" * 3000, 0); u.recvmsg[0].size }
k = Socket.new(:INET, :STREAM, 0)
t { k.connect_nonblock(Addrinfo.tcp("127.0.0.1", 1), exception: false).class }
t { Socket.new(:INET, :STREAM).connect(Addrinfo.tcp("127.0.0.1", 1)) }
t { Socket.new(:INET, :STREAM).connect(Socket.sockaddr_in(1, "127.0.0.1")) }
t { Socket.new(:INET, :STREAM).connect("abc") }
t { Socket.new(:INET, :STREAM).bind(Addrinfo.tcp("192.0.2.1", 0)) }
t { Socket.new(:UNIX, :STREAM).connect(Addrinfo.unix("/nope")) }
t { Socket.new(:FOO, 1) }
t { Socket.new(:INET, "FOO") }
t { Socket.new(:INET, nil) }
t { Socket.new(:INET, :STREAM, 99) }
t { TCPSocket.allocate.addr }
t { TCPSocket.allocate.recv(1) }
t { TCPSocket.instance_method(:getpeereid) }
srv = Socket.new(:INET, :STREAM)
srv.bind(Addrinfo.tcp("127.0.0.1", 0)); srv.listen(1)
t { cl = srv.local_address.connect; pe, ad = srv.accept; r = [np(ad), ad.ip_port == cl.local_address.ip_port, np(pe)]; cl.write("q"); r << pe.recvfrom(5); cl.close; pe.close; r }
t { srv.accept_nonblock(exception: false) }
t { Socket.pair(:UNIX, :DGRAM).map { np(_1) } }
t { Socket.pair(:INET, :STREAM) }
t { Socket.tcp_server_sockets("127.0.0.1", 0) { |l| th = Thread.new { Socket.tcp("127.0.0.1", l[0].local_address.ip_port) { |z| z.write "yo"; z.close_write; z.read } }; w, = l[0].accept; q = w.read; w.write "ok"; w.close; [q, th.value] } }
t { Socket.udp_server_sockets("127.0.0.1", 0) { |l| z = l[0].local_address.connect; z.write "dg"; IO.select(l); Socket.udp_server_recv(l) { |m, src| p m, np(src); src.reply("re") }; z.recv(5) } }
t { Socket.gethostname == File.read("/etc/hostname").chomp }
t { [Socket.getservbyname("http"), Socket.getservbyname("domain", "udp"), Socket.getservbyport(80), Socket.getservbyname("77")] }
t { Socket.getservbyname("nope") }
t { Socket.getservbyport(1, "nope") }
t { Socket.getservbyport(70000) }
t { Socket.getaddrinfo("127.0.0.1", 80) }
t { Socket.getaddrinfo("127.0.0.1", "http", :INET, :STREAM) }
t { Socket.getnameinfo(["AF_INET", 80, "127.0.0.1"], Socket::NI_NUMERICHOST) }
t { Socket.getnameinfo(Socket.sockaddr_in(80, "127.0.0.1"), Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV) }
t { Socket.getnameinfo(5) }
t { Socket.getnameinfo([1]) }
t { [Socket.unpack_sockaddr_in(Socket.pack_sockaddr_in(80, "::1")), Socket.unpack_sockaddr_un(Socket.pack_sockaddr_un("/a")), Socket.sockaddr_un("").bytesize, Socket.sockaddr_un("\0ab").bytesize] }
t { Socket.unpack_sockaddr_in(Socket.pack_sockaddr_un("/a")) }
t { Socket.unpack_sockaddr_un(Socket.pack_sockaddr_in(1, "127.0.0.1")) }
t { Socket.pack_sockaddr_un("a" * 109) }
t { Socket.unpack_sockaddr_in("a") }
t { IPSocket.getaddress("127.0.0.1") }
t { TCPSocket.gethostbyname("127.0.0.1") }
t { Socket.gethostbyname("127.0.0.1") }
[["127.0.0.1", 80], ["127.0.0.1", "http"], ["::1", 0], ["localhost", "http"], ["", 1], ["<any>", 1], ["<broadcast>", 1], [nil, 80], [0x7f000001, 2]].each { |h, q| t { Addrinfo.tcp(h, q) } }
t { [Addrinfo.udp("::1", 0), Addrinfo.ip("::1"), Addrinfo.unix("a\nb"), Addrinfo.unix("a"), Addrinfo.unix("/a", :DGRAM), Addrinfo.unix(""), Addrinfo.unix("\0x")] }
t { Addrinfo.getaddrinfo("127.0.0.1", 80, nil, nil, nil, Socket::AI_CANONNAME) }
t { Addrinfo.getaddrinfo("127.0.0.1", 80, :INET6) }
t { Addrinfo.new(["AF_INET", 80, "host", "127.0.0.1"]) }
t { Addrinfo.new(["AF_INET", 80, "host", "127.0.0.1"], nil, :STREAM, 6) }
t { Addrinfo.new(["AF_FOO", 80, "host", "127.0.0.1"]) }
t { Addrinfo.new(["AF_UNIX", "/x"]) }
t { Addrinfo.new(["AF_INET", 80, "host", "nohost"]) }
t { Addrinfo.new("") }
t { Addrinfo.new("a") }
t { Addrinfo.new(Socket.sockaddr_in(5, "1.2.3.4"), :INET, :STREAM, 17) }
t { Addrinfo.new(Socket.sockaddr_in(5, "1.2.3.4")[0, 6]) }
t { Addrinfo.new(Socket.sockaddr_in(5, "1.2.3.4") + "x", 99, 99, 99) }
%w[10.0.0.1 172.16.0.1 192.168.0.1 127.0.0.1 224.0.0.1 8.8.8.8].each { |i| ad = Addrinfo.ip(i); t { [ad.ipv4?, ad.ipv4_private?, ad.ipv4_loopback?, ad.ipv4_multicast?] } }
%w[:: ::1 ff02::1 fe80::1 fec0::1 fc00::1 ::ffff:1.2.3.4 ::1.2.3.4 ff01::1 ff05::1 ff08::1 ff0e::1].each { |i| ad = Addrinfo.ip(i); t { ad.methods(false).size; Addrinfo.instance_methods(false).grep(/\Aipv6_.*\?/).sort.select { |m| ad.__send__(m) } + [ad.ipv6_to_ipv4] } }
ad = Addrinfo.tcp("127.0.0.1", 80)
t { [ad.ip_address, ad.ip_port, ad.ip_unpack, ad.getnameinfo(3), ad.afamily, ad.pfamily, ad.socktype, ad.protocol, ad.canonname, ad.ip?, ad.unix?, ad.inspect_sockaddr] }
t { ad.unix_path }
t { Addrinfo.unix("/x").ip_address }
t { ad.marshal_dump }
t { Marshal.load(Marshal.dump([ad, Addrinfo.unix("/x"), Addrinfo.tcp("localhost", "http")])) }
t { ad.family_addrinfo("1.2.3.4", 5) }
t { ad.family_addrinfo("1.2.3.4") }
t { [Socket::Option.int(:INET, :SOCKET, :KEEPALIVE, 1), Socket::Option.bool(:INET, :SOCKET, :KEEPALIVE, true), Socket::Option.linger(1, 10), Socket::Option.new(:UNIX, 5, 6, "ab"), Socket::Option.new(:INET, 99, 6, "ab"), Socket::Option.ipv4_multicast_ttl(3), Socket::Option.ipv4_multicast_loop(0)] }
t { Socket::Option.new(:INET, :SOCKET, :KEEPALIVE, "abc").int }
t { Socket::Option.new(:INET, :SOCKET, :KEEPALIVE, "abc").linger }
t { Socket::Option.new(:INET, :IP, :ADD_MEMBERSHIP, [224, 0, 0, 1, 0, 0, 0, 0].pack("C*")) }
t { Socket::Option.new(:INET6, :IPV6, :JOIN_GROUP, [1].pack("@15CI")) }
t { Socket::Option.new(:INET, :SOCKET, :ERROR, [2].pack("i")) }
t { Socket::Option.int(:INET, :SOCKET, :KEEPALIVE, 1).unpack("i") }
an = Socket::AncillaryData
t { [an.new(:INET, :TCP, :NODELAY, ""), an.int(:INET, :IP, :TTL, 5), an.new(:UNIX, :SOCKET, :RIGHTS, [3, 4].pack("ii")), an.ip_pktinfo(Addrinfo.ip("127.0.0.1"), 0), an.ip_pktinfo(Addrinfo.ip("127.0.0.1"), 1, Addrinfo.ip("127.0.0.2")).ip_pktinfo, an.ipv6_pktinfo(Addrinfo.ip("::1"), 1), an.ipv6_pktinfo(Addrinfo.ip("::1"), 1).ipv6_pktinfo] }
t { an.new(:INET, :SOCKET, :TIMESTAMP, [1, 2].pack("qq")).timestamp.to_r }
t { an.new(:INET, :TCP, :NODELAY, "").timestamp }
t { an.new(:INET, :TCP, :NODELAY, "").int }
t { an.new(:INET, :TCP, :NODELAY, "").unix_rights }
t { Socket.getifaddrs.find { |i| i.name == "lo" && i.addr&.ipv4? }.then { |i| [i, i.name, i.ifindex, i.flags, i.addr, i.netmask, i.broadaddr, i.dstaddr] } }
t { Socket.ip_address_list.map(&:inspect).include?("#<Addrinfo: 127.0.0.1>") }
