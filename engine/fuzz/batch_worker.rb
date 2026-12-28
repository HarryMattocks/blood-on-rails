# frozen_string_literal: true

# Fast batch worker: runs many generated Ruby programs in one process start, each in an isolated
# anonymous Module with captured stdout, exception class/message, and normalized backtrace.
# Input file format (UTF-8):
#   <id>\t<byte_len>\n<src bytes>\n...
# Output format (stdout, one JSON-like tab-escaped line per program, plus final RSS line):
#   OK\t<id>\t<escaped_out>\t<exc_class>\t<escaped_exc_msg>\t<escaped_bt>
#   RSS\t<kb>
require "stringio"

def esc(s)
  s.to_s.gsub("\\", "\\\\").gsub("\t", "\\t").gsub("\n", "\\n").gsub("\r", "\\r")
end

def norm(s)
  s.to_s
   .gsub(/0x[0-9a-fA-F]{4,16}/, "0xHEX")
   .gsub(/#<Class:0xHEX>/, "#<Class:0xHEX>")
   .gsub(/#<Module:0xHEX>/, "#<Module:0xHEX>")
end

def norm_bt(bt, tag)
  return "" unless bt
  kept = []
  bt.each do |line|
    break if line.include?("batch_worker.rb")
    kept << norm(line).sub(/\A.*?(\(fuzz:\d+\))/, '\1')
  end
  kept.join(" | ")
end

def current_rss_kb
  File.read("/proc/self/status")[/VmRSS:\s+(\d+)/, 1].to_i
rescue StandardError
  0
end

batch_path = ARGV[0] or abort("usage: batch_worker.rb BATCH_FILE")
raw = File.binread(batch_path)
pos = 0
len = raw.bytesize
real_out = $stdout

while pos < len
  nl = raw.index("\n", pos) or break
  hdr = raw.byteslice(pos, nl - pos)
  pos = nl + 1
  id_s, blen_s = hdr.split("\t", 2)
  blen = blen_s.to_i
  src = raw.byteslice(pos, blen).force_encoding("utf-8")
  pos += blen
  pos += 1 if pos < len && raw.getbyte(pos) == 10

  buf = StringIO.new
  $stdout = buf
  exc_cls = ""
  exc_msg = ""
  bt_s = ""
  tag = "(fuzz:#{id_s})"
  begin
    mod = Module.new
    mod.extend(mod)
    mod.module_eval(src, tag, 1)
  rescue Exception => e
    exc_cls = e.class.name.to_s
    exc_msg = norm(e.message)
    bt_s = norm_bt(e.backtrace, tag)
  ensure
    $stdout = real_out
  end
  out_s = norm(buf.string)
  real_out.write("OK\t#{id_s}\t#{esc(out_s)}\t#{esc(exc_cls)}\t#{esc(exc_msg)}\t#{esc(bt_s)}\n")
  real_out.flush
end

real_out.write("RSS\t#{current_rss_kb}\n")
real_out.flush
