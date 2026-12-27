# Starting programs: options, pipes, and what is left when it goes wrong.
$stdout.sync=true
# Started with a socket as its standard input, which is a pipe or nothing in the copies it makes.
require "socket"
a, b = UNIXSocket.pair
pid = fork do
  $stdin.reopen(b)
  $stdout.puts IO.popen("-", "r+") { |io| if io then io.puts "hi"; io.close_write; io.read else print "got ", $stdin.gets end }
end
Process.wait(pid)
def t(n=nil); print n, " " if n; puts yield.inspect.gsub(/pid \d+/, "pid N").gsub(/0x\h{16}/, "0xN").gsub(/fd \d+/, "fd N"); rescue Exception; puts "#{$!.class}: #{$!.message}"; end
t(1){pid=fork{puts "in"; exit 5}; Process.wait pid; $?.exitstatus}
t(2){pid=fork{raise "x"}; Process.wait2(pid)[1].exitstatus}
t(3){pid=fork{Process.kill(:KILL,$$)}; Process.wait2(pid)[1].termsig}
t(4){pid=fork{Process.kill(:TERM,$$);sleep 1}; Process.wait2(pid)[1].termsig}
t(5){r,w=IO.pipe; if fork then w.close; x=r.read; Process.wait; x else r.close; at_exit{w.print "bye"}; w.print Thread.list.size; exit!(0) if false; $stderr.reopen("/dev/null"); w.print "z"; exit 0 end}
t(6){th=Thread.new{sleep}; r,w=IO.pipe; pid=fork{r.close; w.print th.alive?, th.status.inspect, Thread.list.size, Thread.main==Thread.current; }; w.close; Process.wait pid; th.kill; r.read}
t(7){r,w=IO.pipe; Thread.new{ pid=fork{ w.print Thread.main==Thread.current, Thread.list.size}; Process.wait pid}.join; w.close; r.read}
t(8){r,w=IO.pipe; Thread.new{ if pid=fork then Process.wait pid else w.print Thread.main==Thread.current, "c" end}.join; w.close; [r.read, $?]}
t(9){io=IO.popen("-"); if io then x=io.read; io.close; [x,$?.exitstatus] else puts "child"; exit! 4 end}
t(10){IO.popen("-","r+"){|io| if io then io.puts "hi"; io.close_write; io.read else print "got ", $stdin.gets end}}
t(11){IO.popen("cat","r+"){|io| io.puts "a"; io.close_write; io.read}}
t(12){IO.popen({"A"=>"b"},["sh","-c","echo $A"]).read}
t(13){IO.popen({"A"=>"b"},"echo $A",err: :out).read}
t(14){IO.popen(["cat","/nope"],err: [:child,:out]).read}
t(15){IO.popen("exit 7").close; $?.exitstatus}
t(16){io=IO.popen("sleep 100"); Process.kill(:TERM, io.pid); io.close; $?}.to_s if false
t(17){io=IO.popen("cat","w"); [io.pid.class, io.sync, io.inspect=~/fd/, io.close, io.closed?]}
t(18){IO.popen("nope")}; t(19){IO.popen(["nope"])}; t(20){IO.popen("ls",chdir: "/nope")}; t(21){IO.popen("ls","q")}; t(22){IO.popen("ls",foo: 1)}
t(23){r,w=IO.pipe; pid=spawn("echo a; echo b >&2", out: w, err: w); w.close; Process.wait pid; r.read}
t(24){r,w=IO.pipe; pid=spawn("echo a; echo b >&2", [:out,:err]=> w); w.close; Process.wait pid; r.read}
t(25){r,w=IO.pipe; pid=spawn("echo hi >&5", 5=> w); w.close; Process.wait pid; r.read}
t(26){r,w=IO.pipe; pid=spawn("umask; pwd; ulimit -n; env | sort", out: w, umask: 0o77, chdir: "/", rlimit_nofile: 99, unsetenv_others: true); w.close; Process.wait pid; r.read.lines.reject{_1=~/^_=|SHLVL|OLDPWD/}}
t(27){system({"X"=>nil,"HOME"=>"/q"},"echo $HOME$X")}
t(28){system(["echo","argv0"],"a b","c")}
t(29){r,w=IO.pipe; pid=spawn("ps -o pgid= -p $$", pgroup: true, out: w); w.close; Process.wait pid; r.read.to_i==pid}
t(30){ENV["ZZ"]="1"; `echo $ZZ`}
t(31){`echo é`.encoding}; t(32){`printf '\\377'`.valid_encoding?}
t(33){th=Thread.new{10.times{sleep 0.01; Thread.pass}; :ticked}; system("sleep 0.05"); th.value}
t(34){$0}; t(35){__FILE__==$0}; t(36){$0="hello"; [$0, $0.frozen?, `ps -o args= -p #{$$}`]}; t(37){$0=1}; t(38){$PROGRAM_NAME}
t(39){Process.daemon if false; pid=fork{Process.daemon(true,true); exit 3}; Process.wait2(pid)[1].exitstatus}
t(40){pid=spawn("true"); th=Process.detach(pid); [th.pid==pid, th[:pid]==pid, th.join.value.success?]}
t(41){3.times{|i| spawn("exit #{i}")}; Process.waitall.map{_2.exitstatus}.sort}
t(42){spawn("exit 1"); sleep 0.05; [Process.wait(-1,Process::WNOHANG).class, $?.exitstatus]}
t(43){pid=spawn("sleep 5"); a=Process.wait(pid,Process::WNOHANG); Process.kill("KILL",pid); Process.wait pid; [a,$?.to_s.sub(/\d+/,"")]}
t(44){pid=spawn("kill -STOP $$; exit 2"); Process.wait(pid,Process::WUNTRACED); a=$?.inspect.sub(/\d+/,""); Process.kill(:CONT,pid); Process.wait pid; [a,$?.exitstatus]}
t(45){pid=fork{exec "exit 9"}; Process.wait2(pid)[1].exitstatus}; t(46){exec "nope"}; t(47){exec "ls", chdir: "/nope"}; t(48){exec({},"nope")}
t(49){def Process._fork; puts "hook"; super; end; Process.wait fork{}; }
t(50){trap(:USR1){puts "usr1"}; Process.kill(:USR1,$$); puts "after"; trap(:USR1,"DEFAULT")}
t(51){begin; Process.kill(:TERM,$$); puts "no"; rescue SignalException; $!.message; end}
t(52){Process.last_status.class}
t(53){spawn("true",uid: 0)}; t(54){spawn("true",uid:"nope")}; t(55){Process.wait spawn("true",uid:Process.uid); $?.success?}
t(56){system("exit 1",exception: false)}; t(57){spawn("ls",exception: true)}; t(58){IO.popen("ls",exception: true).close}; t(59){system("ls",exception: 1)}
t(60){Kernel.system("echo k")}; t(61){Process.spawn("true").class}; t(62){Kernel.fork{}.class}
t(63){system("cat", in: "/etc/hostname")}
t(64){system("echo a", out: ["/tmp/bor-io-x","w"]); system("echo b", out: ["/tmp/bor-io-x",File::WRONLY|File::APPEND]); File.read("/tmp/bor-io-x")}; File.delete("/tmp/bor-io-x")
t(65){r,w=IO.pipe; Process.wait spawn("echo x >&#{w.fileno}", w=>w); w.close; r.read}
t(66){r,w=IO.pipe; Process.wait spawn("echo x 2>/dev/null >&#{w.fileno}", err: "/dev/null"); w.close; r.read}
t(67){r,w=IO.pipe; w.close_on_exec=false; Process.wait spawn("echo x 2>/dev/null >&#{w.fileno}", close_others: true, err: "/dev/null"); w.close; r.read}
