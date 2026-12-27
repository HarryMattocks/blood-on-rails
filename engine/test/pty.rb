# Programs on a terminal of their own.
require "pty"
require "io/console"

r, w, pid = PTY.spawn("echo hi; tty >/dev/null && echo tty")
p r.gets, r.gets, r.class, w.class, r.path == w.path, w.sync, r.tty?
Process.wait(pid)
p $?.exitstatus
begin; r.read; rescue Errno::EIO => e; p e.class; end
PTY.spawn("cat") do |out, into, _|
  into.puts "typed"
  p out.gets, out.gets
  into.write "\4"
end
m, s = PTY.open
p m.class, s.class, s.tty?, s.path.start_with?("/dev/"), m.path == "masterpty:#{s.path}", "%o" % (File.stat(s.path).mode & 0o777)
s.puts "x"
p m.gets
s.winsize = [30, 90]
p m.winsize, s.echo?
s.echo = false
p s.echo?
s.raw { |io| p io.echo?; m.write "k"; p io.getc }
s.noecho { p s.echo? }
m.write "q"
p s.getch
m.write "secret\n"
p s.getpass("? "), m.readpartial(20)
p PTY.open { |a, b| [a.closed?, b.closed?] }
pid = spawn("sleep 5")
p PTY.check(pid)
Process.kill(:KILL, pid)
sleep 0.1
begin; PTY.check(pid, true); rescue PTY::ChildExited => e; p e.message == "pty - exited: #{pid}", e.status.termsig; end
begin; PTY.spawn("/nope/x"); rescue SystemCallError => e; p e.class; end
p PTY.spawn({ "V" => "1" }, "sh", "-c", "echo $V") { |q, *| $line = q.gets }, $line
p PTY.singleton_methods(false).sort
