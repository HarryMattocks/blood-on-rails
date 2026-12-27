# WebSockets through a running `bor server`: ruby test/websocket_test.rb PORT [PATH]
# The app must have Action Cable on /cable and allow the origin http://localhost:PORT.
require "socket"
require "json"
require "digest"
require "base64"

PORT = Integer(ARGV.fetch(0))
PATH = ARGV[1] || "/cable"
@failed = 0

def check(name, ok, got = nil)
  puts "#{ok ? "ok  " : "FAIL"} #{name}#{" (got #{got.inspect[0, 300]})" unless ok}"
  @failed += 1 unless ok
end

class WS
  attr_reader :head, :key
  def initialize(path, origin: "http://localhost:#{PORT}", extra: "", early: nil)
    @s = TCPSocket.new("127.0.0.1", PORT)
    @key = Base64.strict_encode64(Random.bytes(16))
    @s.write "GET #{path} HTTP/1.1\r\nHost: localhost:#{PORT}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\n" \
             "Sec-WebSocket-Protocol: actioncable-v1-json, actioncable-unsupported\r\nSec-WebSocket-Key: #{@key}\r\nOrigin: #{origin}\r\n#{extra}\r\n#{early && frame(early)}"
    @head = +""
    @head << (wait and @s.readpartial(1)) until @head.end_with?("\r\n\r\n")
  end

  def wait(t = 8) = @s.wait_readable(t) || raise("nothing arrived in #{t}s")
  def status = head[/\AHTTP\/1.1 (\d+)/, 1].to_i

  def frame(text, op = 1)
    b = text.b
    mask = Random.bytes(4).bytes
    len = b.size < 126 ? [128 | b.size].pack("C") : b.size < 65_536 ? [254, b.size].pack("Cn") : [255, b.size].pack("CQ>")
    [128 | op].pack("C") + len + mask.pack("C4") + b.bytes.each_with_index.map { |x, i| x ^ mask[i % 4] }.pack("C*")
  end

  def send(data) = @s.write(frame(JSON.generate(data)))

  def read
    wait
    op = @s.read(1).ord & 15
    n = @s.read(1).ord & 127
    n = @s.read(2).unpack1("n") if n == 126
    n = @s.read(8).unpack1("Q>") if n == 127
    [op, @s.read(n)]
  end

  def message(&want)
    loop do
      op, body = read
      return [:closed, body] if op == 8
      m = JSON.parse(body) if op == 1
      return m if m && m["type"] != "ping" && (!want || want.(m))
    end
  end

  def rest = (wait; @s.read)
  def close = @s.close
end

a = WS.new(PATH)
check "Rails accepts the socket", a.status == 101, a.head
check "with the right key", a.head[/sec-websocket-accept: (.*?)\r/i, 1] == Base64.strict_encode64(Digest::SHA1.digest(a.key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")), a.head
check "and the cable protocol", a.head =~ /sec-websocket-protocol: actioncable-v1-json/i, a.head
check "Action Cable says welcome", (m = a.message)["type"] == "welcome", m
a.send(command: "subscribe", identifier: { channel: "Nope" }.to_json)
sleep 0.2
op, body = a.read
check "pings keep arriving", op == 1 && body.include?("ping"), body
a.close

no = WS.new(PATH, origin: "http://evil.example")
check "Rails refuses a strange origin itself", no.status == 404, no.head
check "and the refusal is complete", no.rest.include?("Page not found") || no.head =~ /content-length/i
no.close

spoof = WS.new(PATH, origin: "http://evil.example", extra: "x-bor-host: evil.example\r\nX-Bor-Host: evil.example\r\n")
check "x-bor headers from outside are dropped", spoof.status == 404, spoof.head
spoof.close

if (name = ENV["STREAM"])
  many = 50.times.map { WS.new(PATH) }
  many.each { |w| w.message { |x| x["type"] == "welcome" } }
  many.each { |w| w.send(command: "subscribe", identifier: { channel: "Turbo::StreamsChannel", signed_stream_name: name }.to_json) }
  got = many.count { |w| w.message { |x| x["type"] == "confirm_subscription" } }
  check "50 browsers subscribe", got == 50, got
  File.write(ENV.fetch("READY"), "go")
  sizes = many.map { |w| w.message { |x| x["message"] }["message"].bytesize }
  check "one broadcast of 300 KB reaches all 50 whole", sizes.uniq.size == 1 && sizes[0] > 300_000, sizes.tally
  many.each(&:close)
end
exit(@failed.zero? ? 0 : 1)
