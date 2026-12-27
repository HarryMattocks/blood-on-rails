# StringIO as the version that comes with CRuby does it, which a newer gem would hide.
require(defined?(Gem) ? "#{RbConfig::CONFIG["rubyarchdir"]}/stringio" : "stringio")

def try
  p yield
rescue Exception => e
  puts "#{e.class}: #{e.message.sub(/0x\h{16}/, "")}"
end

p StringIO.instance_method(:gets).owner, StringIO.ancestors.first(4).map(&:to_s)
p StringIO.instance_methods(false).sort
p StringIO.instance_method(:puts).owner.instance_methods(false).sort

# opening
try { StringIO.new("a", "r", 1) }
try { StringIO.new(nil) }
try { StringIO.new(1) }
try { StringIO.new("a".freeze).write("b") }
try { StringIO.new("a".freeze, "w") }
try { StringIO.new(+"abc", "w").string }
try { StringIO.new(+"abc", "r").write("x") }
try { StringIO.new(+"abc", "w").read }
try { StringIO.new(+"abc", mode: "a").tap { _1.write("x") }.string }
try { StringIO.new(+"abc", "r", mode: "w") }
try { StringIO.new(+"abc", File::RDWR | File::APPEND).tap { |i| i.write("x"); i.pos = 0; i.write("y") }.string }
try { StringIO.new(+"abc", "zz") }
try { StringIO.new(+"abc", "r:iso-8859-1").external_encoding }
try { StringIO.new(+"abc", "r:utf-8:utf-16le").external_encoding }
try { StringIO.new.external_encoding }
try { StringIO.new(+"abc", "rb").external_encoding }
try { StringIO.new("\uFEFFabc", "r:BOM|utf-8").tap { |i| p i.pos }.read }
try { StringIO.open("abc") { |i| $kept = i; i.read(2) } }
try { $kept.string }
try { $kept.size }
try { $kept.read }
try { $kept.closed? }
try { StringIO.open("abc") { raise "no" } }
try { StringIO.allocate.read }
class Quiet < StringIO; def initialize(*) = nil; end
try { Quiet.new.string }
class Loud < StringIO; def initialize(a, b) = super(a + b); end
try { Loud.new("x", "y").read }
try { Loud.open("x", "y") { |i| [i.class, i.read] } }
try { StringIO.new("a").freeze.read }
try { StringIO.new("a").inspect.sub(/0x\h+/, "") }

# closing
i = StringIO.new(+"text")
try { [i.closed?, i.closed_read?, i.closed_write?] }
try { i.close_read }
try { i.read }
try { i.close_read }
try { [i.closed?, i.closed_read?, i.closed_write?] }
try { i.close_write }
try { i.write("a") }
try { i.closed? }
try { i.seek(0) }
try { i.close }
try { i.string }
try { StringIO.new("a".freeze).close_write }
try { StringIO.new(+"a", "w").close_read }

# sharing
i = StringIO.new(+"one\ntwo\nthree\n")
j = i.dup
i.gets
try { [j.pos, j.lineno, j.gets, i.pos, i.lineno] }
i.close
try { [j.closed?, i.closed?] }
k = StringIO.new(+"zz")
try { k.reopen(j).equal?(k) }
try { k.gets }
try { j.eof? }
try { k.reopen(+"new", "r").read }
try { k.reopen(3) }
try { k.reopen(nil) }
o = Object.new
def o.to_strio = 5
try { k.reopen(o) }
def o.to_strio = StringIO.new("from o")
try { k.reopen(o).read }
i = StringIO.new(+"abc")
i.read(1)
try { i.string = "xyz".freeze }
try { [i.pos, i.read] }
try { i.write("a") }
try { i.string = 5 }

# position
i = StringIO.new(+"0123456789")
try { i.seek(3); i.read(2) }
try { i.seek(-2, IO::SEEK_CUR); i.read(2) }
try { i.seek(-2, IO::SEEK_END); i.read }
try { i.seek(-20, 2) }
try { i.seek(0, 9) }
try { i.seek(0, nil) }
try { i.seek(2**63 - 1, 1) }
try { i.seek(2**64) }
try { i.seek }
try { i.pos = -1 }
try { i.pos = 2**62 + 5; [i.pos, i.eof?, i.read, i.read(1), i.gets, i.getc, i.getbyte] }
try { i.write("a") }
try { i.pos = 20; i.write("a"); i.string }
try { i.lineno = 2**62; i.rewind; i.lineno }
try { i.lineno = "a" }
try { i.truncate(3); i.string }
try { i.truncate(6); i.string }
try { i.truncate(-1) }
try { i.size }

# characters
i = StringIO.new(+"aé日\xFFz")
try { i.each_char.to_a }
try { i.rewind; i.each_byte.first(4) }
try { i.rewind; i.each_codepoint.to_a }
try { i.pos }
try { i.rewind; i.getc; i.getc }
try { i.ungetc("é"); i.string }
try { i.ungetc(0x65e5); [i.pos, i.read(3)] }
try { i.rewind; i.ungetc("start"); [i.pos, i.string] }
try { i.pos = 30; i.ungetc("X"); [i.pos, i.string] }
try { i.pos = 40; i.ungetbyte(0x141); [i.pos, i.string.bytesize] }
try { i.ungetbyte("ab"); i.pos }
try { i.ungetbyte(2**70 + 66); i.getbyte }
try { i.ungetbyte(-1); i.getbyte }
try { i.ungetbyte(nil) }
try { i.ungetc(0xd800) }
try { i.ungetc(0x110000) }
try { i.ungetc(-1) }
try { i.ungetc(2**40) }
%w[us-ascii ascii-8bit iso-8859-1 utf-8 euc-jp].each do |e|
  [300, 128, 0xd800, 2**31 - 1, -1].each { |c| try { [e, c, StringIO.new((+"").force_encoding(e)).tap { _1.ungetc(c) }.string.bytes] } }
end
try { StringIO.new(+"".b).tap { _1.ungetc(200) }.string }
try { StringIO.new((+"x").force_encoding("euc-jp")).tap { _1.ungetc("日") }.string }
try { StringIO.new("a".freeze).ungetc("b") }
try { StringIO.new("").readchar }
try { StringIO.new("").readbyte }
try { StringIO.new("ab").readchar }
try { StringIO.new("ab").readbyte }

# lines
text = "one\r\ntwo\n\n\n\nthree\r\n\r\nfour é日 five\nsix"
[[], [nil], [""], ["o"], ["ee"], [5], ["\n", 3], [nil, 4], ["", 6], ["\r\n"], ["é"], [16], [17], [18]].each do |args|
  [{}, { chomp: true }].each do |opts|
    try { [args, opts, StringIO.new(text).each_line(*args, **opts).to_a] }
    try { StringIO.new(text).readlines(*args, **opts).size }
    i = StringIO.new(text)
    try { [i.gets(*args, **opts), i.pos, i.lineno, i.gets(*args, **opts), i.pos] }
  end
end
try { StringIO.new("\n\n\n").gets("") }
try { StringIO.new("a").gets(0) }
try { StringIO.new("a").each(0) {} }
try { StringIO.new("a").each(0).class }
try { StringIO.new("a").each(0).to_a }
try { StringIO.new("a").readlines(0) }
try { StringIO.new("a").gets(1, 2) }
try { StringIO.new("a").gets(1, 2, 3) }
try { StringIO.new("a").gets(:a) }
try { StringIO.new("a").gets(foo: 1) }
try { StringIO.new("a").gets("é".encode("euc-jp")) }
try { StringIO.new("a\nb".encode("utf-16le")).gets }
try { StringIO.new("a\nb".encode("utf-16le")).gets("b") }
long = ("x" * 700 + "--") * 3
i = StringIO.new(long)
try { [i.gets("--", chomp: true).size, i.pos, i.gets("--", chomp: true).size, i.pos, i.gets("--", chomp: true).size, i.pos] }
i = StringIO.new("l1\nl2\n")
i.gets
try { $_ }
i.readline
try { $_ }
i.gets
try { $_ }
try { i.readline }
try { StringIO.new("a\nb\n").each_line.with_index.to_a }
try { StringIO.new("a\nb\n").each.size }
try { StringIO.new("a\nb\n").map(&:chomp) }

# reading
i = StringIO.new(+"héllo wörld")
try { [i.read(3), i.read.encoding, i.read, i.read(0), i.read(1), i.read(nil)] }
buf = +"buffer"
try { i.rewind; [i.read(4, buf).equal?(buf), buf, buf.encoding] }
try { [i.read(nil, buf), buf.encoding] }
try { [i.read(5, buf), buf] }
try { [i.read(0, buf), buf] }
try { i.read(-1) }
try { i.read(1, "a".freeze) }
try { i.read(1, 2, 3) }
try { i.read(1, 5) }
try { [i.pread(3, 1), i.pread(100, 8), i.pread(0, 100), i.pread(3, 1, buf), buf] }
try { i.pread(-1, 0) }
try { i.pread(1, -1) }
try { i.pread(1, 100) }
try { i.pread(1) }
i.rewind
try { [i.sysread(2), i.readpartial(3), i.read_nonblock(2), i.sysread] }
try { i.sysread(1) }
try { i.sysread }
try { i.readpartial(1) }
try { i.read_nonblock(1) }
try { i.read_nonblock(1, exception: false) }
try { i.read_nonblock }

# writing
i = StringIO.new
try { [i.write, i.write(1, :b, nil, "é"), i.string, i.string.encoding] }
try { [i << 1 << "a", i.print("x", 2), i.puts([1, [2]], nil), i.puts, i.printf("%03d", 5), i.putc("éa"), i.putc(321)].size }
try { i.string }
try { [i.syswrite("ab"), i.write_nonblock("cd"), i.write_nonblock("e", exception: false)] }
try { i.putc(nil) }
try { i.pos = 1; i.write("ZZ"); i.string }
try { i.write("\xff".b); i.string.valid_encoding? }
try { i.write("é".encode("iso-8859-1")); i.string[2, 8] }
try { i.write("\xff".dup.force_encoding("euc-jp")) }
try { StringIO.new((+"").force_encoding("us-ascii")).tap { _1.write("é") }.string.encoding }
try { StringIO.new((+"").b).tap { _1.write("é") }.string }
try { StringIO.new((+"é").b).tap { |s| s.read; s.write("é") }.string }
try { StringIO.new(+"é", "r+").tap { |s| s.read; s.write("\xE9".b) }.string }
s = +"will freeze"
i = StringIO.new(s)
s.freeze
try { i.write("a") }
try { i.write("") }
try { i.putc("a") }
try { i.ungetc("a") }
try { i.ungetbyte("a") }
try { i.truncate(0) }

# encodings
i = StringIO.new(+"aé")
try { i.set_encoding("iso-8859-1").equal?(i) }
try { [i.string.encoding, i.read, i.external_encoding, i.internal_encoding] }
try { i.set_encoding(nil); i.external_encoding }
try { i.set_encoding("utf-8:euc-jp"); i.external_encoding }
try { i.set_encoding(Encoding::UTF_8, nil); i.string.encoding }
try { i.set_encoding }
try { i.set_encoding(5) }
try { i.binmode; [i.string.encoding, i.external_encoding] }
["\uFEFFa", "\xFE\xFF\0a", "\xFF\xFEa\0", "\xFF\xFE\0\0a\0\0\0", "\0\0\xFE\xFF\0\0\0a", "a", ""].each do |t|
  i = StringIO.new(t.b)
  try { [i.set_encoding_by_bom, i.pos, i.string.encoding, i.external_encoding] }
end

# what a file would do
i = StringIO.new
try { [i.tty?, i.isatty, i.pid, i.fileno, i.fsync, i.sync, (i.sync = 5), i.flush.equal?(i)] }
try { i.fcntl }
try { Marshal.dump(i) }

$stdout = i
puts "caught", 5
print "x"
p :y
$stdout.printf("%s", 1)
$stdout = STDOUT
p i.string
class Up < StringIO; def write(*a) = super(*a.map { _1.to_s.upcase }); end
u = Up.new
u.puts("a", "b")
u << "c"
u.print("d")
u.printf("%s", "e")
u.putc("f")
u.syswrite("g")
p u.string
class Shout < StringIO; def getc = "!"; def gets(*) = "line"; def read(*) = nil; end
try { [Shout.new("a").readchar, Shout.new("a").readline, Shout.new("ab").each_char.to_a] }
try { Shout.new("a").sysread(1) }
