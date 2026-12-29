#!/bin/sh
# Exercises packed-field limits and epoch wraparound on a BOR_SMALL_LIMITS=1 build.
# Usage: test/small_limits.sh [FOLDER with rb and cmd.img/ruby.img built with BOR_SMALL_LIMITS=1]
set -e
d=${1:-${BOR_OUT:-$HOME/.local/share/bor/out-small}}; img=$d/cmd.img; [ -e "$img" ] || img=$d/ruby.img
run() { "$d/rb" "$img" ruby -W0 "$@"; }

# 1. Epoch wraparound (limit_epoch = 64): method, const, civ, shape, global, code_gen + inline-block fi fallback.
run -e '
class WrapT
  X = 0
  def val; 0; end
end
obj = WrapT.new
200.times do |i|
  WrapT.define_method(:val) { i }
  raise "stale method at #{i}" unless obj.val == i
  WrapT.send(:remove_const, :X)
  WrapT.const_set(:X, i)
  raise "stale const at #{i}" unless WrapT::X == i
  WrapT.instance_variable_set(:"@c#{i}", i)
  raise "stale civ at #{i}" unless WrapT.instance_variable_get(:"@c#{i}") == i
  obj.instance_variable_set(:"@o#{i}", i)
  raise "stale iv at #{i}" unless obj.instance_variable_get(:"@o#{i}") == i
  $__wrap_g = i
  raise "stale global at #{i}" unless $__wrap_g == i
end
def rec_blk(n)
  return yield(n) if n == 0
  rec_blk(n - 1) { |x| yield(x + 1) }
end
r = rec_blk(45) { |x| x * 2 }
raise "bad rec_blk #{r}" unless r == 90
puts "PASS epoch_wrap + inline_blk_fi"
'

# 2. Compiler limits: locals (2000), single iseq bytecode length (8192), catches (512).
run -e '
r1 = begin; eval((1..2100).map { |i| "v#{i} = #{i}" }.join("; ")); :ok; rescue SyntaxError; :syntax; end
raise "expected SyntaxError for locals, got #{r1}" unless r1 == :syntax
r2 = begin; eval("x = 0\n" + ("x = x + 1\n" * 2000) + "x"); :ok; rescue SyntaxError; :syntax; end
raise "expected SyntaxError for iseq_code, got #{r2}" unless r2 == :syntax
r3 = begin; eval("begin; 1; rescue; 2; end\n" * 600); :ok; rescue SyntaxError; :syntax; end
raise "expected SyntaxError for catches, got #{r3}" unless r3 == :syntax
puts "PASS locals + iseq_code + catches"
'

# 3. Value-stack splat limit (limit_stack_slots = 262144).
run -e '
def eat(*a); a.size; end
r = begin; eat(*Array.new(270_000, 1)); :ok; rescue SystemStackError; :stack; end
raise "expected SystemStackError, got #{r}" unless r == :stack
puts "PASS stack_splat"
'

# 4. Single-chunk / string byte limit (limit_more_chunk_bytes = 262144) + clean recovery.
run -e '
s = "Z" * 270_000
r = begin; eval("x = #{s.inspect}; x.bytesize"); :ok; rescue NoMemoryError; :nomem; end
raise "expected NoMemoryError for >256KB literal, got #{r}" unless r == :nomem
raise "vm broken after recovery" unless eval("40 + 2") == 42
puts "PASS single_chunk_bytes + recovery"
'

# 5. Total more_chunks / code storage limit (limit_more_chunks = 14) + atomic rollback (freeing OFF).
run -e '
kept = []
hit = false
pad = "P" * 50_000
200.times do |i|
  begin
    kept << eval("->(a) { s = #{(pad + i.to_s).inspect}; a + #{i} + s.bytesize }")
  rescue NoMemoryError
    hit = true
    break
  end
end
raise "expected NoMemoryError hitting chunk limit, kept=#{kept.size}" unless hit && kept.size > 0
kept.each_with_index do |fn, i|
  want = 5 + i + (50_000 + i.to_s.bytesize)
  got = fn.call(5)
  raise "corrupted closure #{i}: got #{got} want #{want}" unless got == want
end
puts "PASS more_chunks_limit (freeing OFF, kept=#{kept.size})"
'

# 6. Same chunk/code limit under BOR_CODE_GC=1 BOR_CODE_GC_AUDIT=1 + rollback verification.
BOR_CODE_GC=1 BOR_CODE_GC_AUDIT=1 run -e '
kept = []
hit = false
pad = "Q" * 50_000
200.times do |i|
  begin
    kept << eval("->(a) { s = #{(pad + i.to_s).inspect}; a + #{i} + s.bytesize }")
  rescue NoMemoryError
    hit = true
    break
  end
end
raise "expected NoMemoryError under code_gc, kept=#{kept.size}" unless hit && kept.size > 0
GC.start
kept.each_with_index do |fn, i|
  want = 7 + i + (50_000 + i.to_s.bytesize)
  got = fn.call(7)
  raise "corrupted closure #{i}: got #{got} want #{want}" unless got == want
end
# Also verify dead units free chunks and allow new evals after GC!
kept.clear
GC.start; GC.start
raise "expected eval to succeed after reclaiming dead units" unless eval("100 + 23") == 123
puts "PASS more_chunks_limit (BOR_CODE_GC=1 + audit + reclaim)"
'

# 7. img_iseqs / code_words limit via many tiny evals + atomic rollback.
run -e '
kept = []
hit = false
20_000.times do |i|
  begin
    kept << eval("->(x) { x + #{i} }")
  rescue NoMemoryError
    hit = true
    break
  end
end
raise "expected NoMemoryError hitting img_iseqs/code_words limit, kept=#{kept.size}" unless hit && kept.size > 0
[0, kept.size / 2, kept.size - 1].each do |j|
  raise "bad closure #{j}" unless kept[j].call(10) == j + 10
end
puts "PASS img_iseqs/code_words limit (kept=#{kept.size})"
'

echo "small_limits: ALL PASSED"
