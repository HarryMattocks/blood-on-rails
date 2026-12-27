require "ffi"
def t(name) = begin; puts("#{name}: #{yield.inspect}"); rescue Exception => x; puts "#{name}: #{x.class}: #{x.message}"; end
module C
  extend FFI::Library
  ffi_lib FFI::Library::LIBC
  attach_function :strlen, [:string], :size_t
  attach_function :abs, [:int], :int
  attach_function :strtod, %i[string pointer], :double
  attach_function :snprintf, %i[pointer size_t string varargs], :int
  attach_function :getenv, [:string], :string
  callback :compare, %i[pointer pointer], :int
  attach_function :qsort, %i[pointer size_t size_t compare], :void
  attach_function :usleep, [:uint], :int, blocking: true
  attach_function :div, %i[int int], (Class.new(FFI::Struct) { layout :quot, :int, :rem, :int }).by_value
end
class Point < FFI::Struct
  layout :x, :int32, :y, :double, :name, [:char, 8], :next, :pointer, :flag, :bool
end
t("strlen") { [C.strlen("hello"), C.strlen(""), C.strlen("é")] }
t("bad arg") { C.strlen(5) }
t("count") { C.abs }
t("abs") { [C.abs(-5), C.abs(2**31 - 1)] }
t("range") { C.abs(2**40) }
t("double") { C.strtod("2.5abc", nil) }
t("out pointer") { FFI::MemoryPointer.new(:pointer) { |p| s = FFI::MemoryPointer.from_string("2.5abc"); C.strtod(s, p) rescue 0; break p.read_pointer.null? } }
t("varargs") { b = FFI::MemoryPointer.new(:char, 64); n = C.snprintf(b, 64, "%d %s %.2f %lu", :int, 5, :string, "x", :double, 1.255, :ulong, 2**63); [n, b.read_string] }
t("callback") { a = [5, 3, 9, 1]; p = FFI::MemoryPointer.new(:int, 4).write_array_of_int(a); C.qsort(p, 4, 4) { |x, y| x.read_int <=> y.read_int }; p.read_array_of_int(4) }
t("callback raise") { p = FFI::MemoryPointer.new(:int, 2).write_array_of_int([2, 1]); C.qsort(p, 2, 4, proc { |x, y| 0 }); :fine }
t("struct") { s = Point.new; s[:x] = -7; s[:y] = 1.25; s[:name].to_ptr.put_string(0, "abc"); s[:flag] = true; [s[:x], s[:y], s[:name].to_s, s[:next].null?, s[:flag], Point.size, Point.offset_of(:y), Point.members] }
t("struct ptr") { a = Point.new; a[:x] = 3; b = Point.new; b[:next] = a.pointer; Point.new(b[:next])[:x] }
t("by value") { r = C.div(17, 5); [r[:quot], r[:rem]] }
t("bounds") { FFI::MemoryPointer.new(:int, 2).get_int(8) }
t("pointer") { p = FFI::MemoryPointer.new(:uint8, 8); p.put_uint32(0, 0xdeadbeef); p.put_int16(4, -2); [p.get_bytes(0, 6).bytes, p.get_uint16(4), p.size, (p + 4).get_int16(0), p.slice(4, 2).size] }
t("function") { f = FFI::Function.new(:int, %i[int int]) { |a, b| a * b }; [f.call(6, 7), FFI::Function.new(:int, %i[int int], FFI::Pointer.new(f.address)).call(2, 3)] }
t("missing") { Module.new { extend FFI::Library; ffi_lib FFI::Library::LIBC; attach_function :no_such_thing_x, [], :int } }
t("enum") { m = Module.new { extend FFI::Library; ffi_lib FFI::Library::LIBC; enum :e, [:a, 1, :b, :c, 10]; attach_function :labs, :abs, [:e], :e }; [m.labs(:b), m.labs(10), m.labs(5)] }
t("blocking") { s = Time.now; 3.times.map { Thread.new { C.usleep(200_000) } }.each(&:join); Time.now - s < 0.5 }
t("buffer") { b = FFI::Buffer.new(:long, 2); b.put_array_of_long(0, [1, -1]); b.get_array_of_long(0, 2) }
t("errno") { C.strtod("1e999", nil); FFI.errno }
t("many") { 5000.times.sum { |i| C.strlen("x" * (i % 10)) } }
GC.start
t("still") { C.abs(-1) }
