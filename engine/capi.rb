# frozen_string_literal: true

# Numbers the functions under `/// c: NAME` lines in src/capi.blood, for both sides: src/capi_ops.blood and c/capi_ops.h.
# Run it after adding one.
names = []
path = File.join(__dir__, "src/capi.blood")
pending = nil
File.foreach(path) do |line|
  if line =~ %r{\A/// c: (\w+)$} then pending = $1
  elsif pending && line =~ /\A(?:pub |@\w+ )*fn (\w+)\(mut vm: Vm(.*?)\) (?:->|needs|\{)/
    names << [pending, $1, $2.count(":"), line.include?("fails")]
    pending = nil
  elsif pending && !line.start_with?("///") then abort "`c:` line without a function: #{pending}"
  end
end
abort "too many arguments: #{names.find { |n| n[2] > 5 }}" if names.any? { |n| n[2] > 5 }
arms = names.each_with_index.map { |(_, fn, n, fails), i| "        #{i} => #{fn}(mut vm#{%w[a b c d e].first(n).map { |x| ", #{x}" }.join})#{'?' if fails}," }
File.write File.join(__dir__, "src/capi_ops.blood"), <<~B
  // Written by capi.rb. Do not edit.
  namespace rb

  fn capi_op(mut vm: Vm, op: u32, a: u64, b: u64, c: u64, d: u64, e: u64) -> u64 needs { Os } fails { Rb } {
      match op {
  #{arms.join("\n")}
          _ => FAIL,
      }
  }
B
File.write File.join(__dir__, "c/capi_ops.h"), <<~B
  /* Written by capi.rb. Do not edit. */
  enum {
  #{names.each_with_index.map { |(n, *), i| "  OP_#{n} = #{i}," }.join("\n")}
    OP_COUNT = #{names.size}
  };
B
