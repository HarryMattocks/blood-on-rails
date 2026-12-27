# Writes src/signatures.blood: what Method#arity, #parameters, #source_location and #original_name say of CRuby's own methods.
# Run it with the CRuby the engine follows: ruby --disable-gems signatures.rb
# A line starting with "@" names whose methods follow, "Array#" or "File."; "<" or ">" names their file (built in, or in the library).
# Then "name arity [parameters line] [=first name]", with one letter for each kind of parameter.
abort "run with --disable-gems" if defined?(Gem)
%w[set monitor stringio strscan etc fcntl io/wait io/nonblock io/console socket].each { |f| require f }
KINDS = { req: "r", opt: "o", rest: "*", keyreq: "q", key: "k", keyrest: "K", block: "b", nokey: "n" }
require "rbconfig"
LIB = "#{RbConfig::CONFIG["rubylibdir"]}/"

out, seen, todo = [], {}, [Object]
write = lambda do |owner, cls|
  file = nil
  list = (cls.instance_methods(false) + cls.private_instance_methods(false)).uniq.sort.map { |n| cls.instance_method(n) }
  list = list.select { |m| m.owner.equal?(cls) }.sort_by { |m| [m.source_location&.first.to_s, m.name] }
  out << "@#{owner}" unless list.empty?
  list.each do |m|
    path, line = m.source_location
    text = "#{m.name} #{m.arity}"
    if path
      now = path.start_with?("<internal:") ? path : path.start_with?(LIB) ? ">#{path.delete_prefix(LIB)}" : abort("where is #{path}?")
      out << (file = now) unless file == now
      names = m.parameters.map { |k, n| "#{KINDS.fetch(k)}#{n}" }.join(",")
      text << " #{names.empty? ? "-" : names} #{line}"
    end
    text << " =#{m.original_name}" if m.original_name != m.name
    out << text
  end
end
until todo.empty?
  m = todo.shift
  next if seen[m] || m.name.nil?
  seen[m] = true
  write.("#{m.name}#", m)
  write.("#{m.name}.", m.singleton_class)
  m.constants(false).sort.each { |c| next if m.autoload?(c); v = m.const_get(c); todo << v if Module === v }
end
write.("ENV.", ENV.singleton_class)
write.("main.", TOPLEVEL_BINDING.receiver.singleton_class)

text = out.join("\n").gsub("\\", "\\\\\\\\").gsub('"', '\"').gsub("$", "$$").gsub("\n", "\\n")
File.write("#{__dir__}/src/signatures.blood", "// Made by signatures.rb from CRuby #{RUBY_VERSION}. Do not edit.\nnamespace rb\n\npub const SIGNATURES: str = \"#{text}\"\n")
puts "#{out.size} lines, #{out.join("\n").size} bytes"
