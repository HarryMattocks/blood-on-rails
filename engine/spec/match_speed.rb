# How fast the common ways of matching are, in nanoseconds each. Run it with CRuby and with the engine.
text = "GET /users/42/posts?page=3 HTTP/1.1 host example.com user Jöhn <john@example.com> 2024-05-06T07:08:09Z\n"
ascii = "GET /users/42/posts?page=3 HTTP/1.1 host example.com user John <john@example.com> 2024-05-06T07:08:09Z\n"
long = ascii * 200
def timed(name, times)
  t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  n = 0
  i = 0
  while i < times
    n += 1 if yield
    i += 1
  end
  took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t
  puts format("%-22s %8.1f ns", name, took / times * 1e9)
end
timed("match? literal", 100_000) { /example/.match?(ascii) }
timed("match? miss", 100_000) { /exbmple/.match?(ascii) }
timed("match? anchored", 100_000) { /\AGET /.match?(ascii) }
timed("=~ groups", 50_000) { /(\d+)-(\d+)-(\d+)/ =~ ascii && $2 }
timed("match names", 50_000) { /(?<year>\d+)-(?<mon>\d+)/.match(ascii)[:mon] }
timed("match? utf-8", 100_000) { /\p{Alpha}+@/.match?(text) }
timed("match? nocase", 50_000) { /HTTP\/1\.\d HOST/i.match?(ascii) }
timed("email", 20_000) { /[\w.+-]+@\w+\.\w+/.match?(ascii) }
timed("interpolated", 50_000) { /us#{"er"}/.match?(ascii) }
timed("case/when", 50_000) { case ascii when /\APOST/ then 1 when /\APUT/ then 2 when /\AGET/ then 3 end }
timed("long miss", 2_000) { /zebra/.match?(long) }
timed("walk a long string", 20) do
  at = 0
  n = 0
  while (m = /<(\w+)@/.match(long, at))
    at = m.end(0)
    n += 1
  end
  n == 200
end
