# ruby -rbundler/setup hidden.rb, in an app's folder: the compiler is many modules laid over one class. A method that
# never passes on (`super`) hides every method of the same name in the modules below it. Lists those.
require File.expand_path("../compiler/build", __dir__)
Bor::App.new(".")
mine = Bor::Compiler.ancestors.take_while { _1 != Object }.select { |m| m == Bor::Compiler || m.name.to_s.start_with?("Bor::") }
bodies = Hash.new do |h, file|
  found = {}
  walk = ->(n) { found[[n.name, n.location.start_line]] = n if n.is_a?(Prism::DefNode); n.compact_child_nodes.each(&walk) }
  walk[Prism.parse_file(file).value]
  h[file] = found
end
passes_on = lambda do |n|
  n.is_a?(Prism::SuperNode) || n.is_a?(Prism::ForwardingSuperNode) || (n.is_a?(Prism::CallNode) && %i[super_method method].include?(n.name)) || (!n.is_a?(Prism::DefNode) && n.compact_child_nodes.any?(&passes_on))
end
named = Hash.new { |h, k| h[k] = [] }
mine.each { |m| (m.instance_methods(false) + m.private_instance_methods(false)).each { |name| of = m.instance_method(name); of = of.super_method while of && of.owner != m; next unless of; f, l = of.source_location; named[name] << [m, f, l] if f&.include?("/compiler/") } }
hidden = named.filter_map do |name, list|
  next if list.size < 2
  at = list.index { |_, f, l| d = bodies[f][[name, l]] and d.body && !passes_on[d.body] || (d && d.body.nil?) }
  next if at.nil? || at == list.size - 1
  "#{name}: #{File.basename(list[at][1])}:#{list[at][2]} hides #{list[at + 1..].map { |_, f, l| "#{File.basename(f)}:#{l}" }.join(", ")}"
end
puts hidden.sort, "#{named.size} names, #{hidden.size} hidden"
