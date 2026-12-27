# What a stream does while other threads run, and what its buffers show.
require "tmpdir"
require "io/wait"

def try
  p yield
rescue Exception => e
  puts "#{e.class}: #{e.message}"
end

# A reader that waits stops nobody else.
r, w = IO.pipe
order = Queue.new
reader = Thread.new { order << [:read, r.gets] }
Thread.pass until reader.stop?
order << [:first, 1]
w.puts "line"
reader.join
p order.size.times.map { order.pop }

# Closing wakes who waits.
waiting = Thread.new { r.read } rescue nil
waiting.report_on_exception = false
Thread.pass until waiting.stop?
r.close
try { waiting.value }

# Writers of one stream do not mix their texts.
r, w = IO.pipe
all = Thread.new { r.read }
8.times.map { |i| Thread.new { 50.times { w.write("#{i}" * 3000 + "\n") } } }.each(&:join)
w.close
lines = all.value.lines
p lines.size, lines.all? { |line| line.chomp.squeeze.size == 1 && line.size == 3001 }

r, w = IO.pipe
r.timeout = 0.05
try { r.read(1) }
try { IO.select([r], nil, nil, 0.01) }
w << "ab"
p IO.select([r], [w], nil, 1) == [[r], [w], []]
p r.getc, IO.select([r], nil, nil, 0) == [[r], [], []], r.nread, r.ready?.nil?
try { r.read_nonblock(5) }
try { r.read_nonblock(5) }
try { r.sysread(1) } if false
w.close
try { r.readpartial(1) }
try { r.read_nonblock(1, exception: false) }

Dir.mktmpdir do |dir|
  path = "#{dir}/f"
  File.open(path, "w+") do |f|
    f << "one\ntwo\n"
    p File.size(path), f.pos
    f.flush
    p File.size(path)
    f.rewind
    p f.gets, f.pos, f.sysseek(0, IO::SEEK_CUR) rescue puts("#{$!.class}: #{$!.message}")
    f.ungetc("é")
    p f.pos, f.read
    f.pos = 4
    f.write("TWO")
    f.seek(0)
    p f.read, f.eof?, f.lineno
  end
  a = File.open(path, "a+")
  b = File.open(path)
  a.puts "three"
  a.flush
  p b.readlines(chomp: true), b.lineno, $.
  a.flock(File::LOCK_EX)
  p b.flock(File::LOCK_EX | File::LOCK_NB)
  got = Thread.new { b.flock(File::LOCK_EX) }
  Thread.pass until got.stop?
  a.close
  p got.value
  c = b.dup
  b.close
  p c.closed?, c.rewind, c.read(3)
  c.reopen(path, "w")
  c.write "x"
  c.close
  p File.read(path)
  pid = fork { exec("cat", in: path) }
  Process.wait(pid)
  puts
  io = IO.popen(["sh", "-c", "read a; echo got $a; exit 3"], "r+")
  io.puts "this"
  io.close_write
  p io.read, io.close, $?.exitstatus
end
