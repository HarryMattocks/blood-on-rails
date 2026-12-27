# frozen_string_literal: true

# Writes src/natives.blood: the numbered table of built-in methods. A built-in is a Blood function under a line like
#
#   /// rb: Array#push/-1 Array#append/-1
#
# `Class#name/arity` is an instance method, `Class.name/arity` a class method, and a leading `-` makes it private.
# Arity is exact from 0, or -1 for any number and -2 for one or more, as in Ruby.
DIR = File.join(__dir__, "src")

entries = []
Dir[File.join(DIR, "*.blood")].sort.each do |path|
  next if path.end_with?("natives.blood")

  names = nil
  File.foreach(path) do |line|
    if line =~ %r{\A/// rb: (.+)}
      (names ||= []).concat($1.split)
    elsif names && line =~ /\A(?:pub |@\w+ )*fn (\w+)\(/
      entries << [$1, names, line.include?("fails")]
      names = nil
    elsif names && !line.start_with?("///")
      abort "#{path}: `rb:` line without a function: #{names.join(' ')}"
    end
  end
end

# A private name, which starts with `__`, as Vm.intern has it.
own = ->(name) { name.sub(/\A__(?!(?:send|id|method|callee|dir)__\z)/, "\\u{1}") }

seen = {}
rows = entries.each_with_index.flat_map do |(fn, names, _), id|
  names.map do |name|
    name =~ %r{\A(-?)([A-Z][\w:]*)([#.])(.+)/(-?\d+)\z} or abort "bad built-in name: #{name}"
    hidden, owner, dot, method, arity = $~.captures
    abort "defined twice: #{name}" if seen[owner + dot + method]
    seen[owner + dot + method] = true
    %(    ("#{owner}", #{dot == '.'}, "#{own[method].gsub('$', '$$')}", #{id}, #{arity}, #{hidden == '-' ? 1 : 0}),)
  end
end
arms = entries.each_with_index.map { |(fn, _, fails), id| "        #{id} => #{fn}(mut vm, a)#{'?' if fails}," }

File.write File.join(DIR, "natives.blood"), <<~B
  // Written by natives.rb. Do not edit.
  namespace rb

  /// Class, whether it is a class method, name, number, arity, visibility.
  pub const NATIVES: [(str, bool, str, u32, i32, u8); #{rows.size}] = [
  #{rows.join("\n")}
  ]

  pub fn native(mut vm: Vm, id: u32, a: Args) -> u64 needs { Os } fails { Rb } {
      match id {
  #{arms.join("\n")}
          _ => NIL,
      }
  }
B
puts "#{entries.size} functions, #{rows.size} methods"
