# ruby test/names.rb: the compiler is many modules laid over one class. A method of one that takes other arguments than
# the method of the same name in another is a clash of names and not a refinement: lists those.
require "prism"
files = Dir[File.expand_path("../compiler/*.rb", __dir__)].sort
over = files.flat_map { File.read(_1).scan(/^    prepend (\w+)/).flatten } + ["Compiler"]
seen = Hash.new { |h, k| h[k] = [] }
files.each do |file|
  walk = lambda do |node, mod|
    # What a small class of its own defines is its own.
    next if node.is_a?(Prism::CallNode) && node.block && (node.name == :new || node.name == :define)
    mod = [*mod, node.constant_path.slice] if node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
    if node.is_a?(Prism::DefNode) && node.receiver.nil? && mod.size == 2 && over.include?(mod[1])
      ps = node.parameters
      least = (ps&.requireds&.size || 0) + (ps&.posts&.size || 0)
      most = ps&.rest || ps&.keyword_rest.is_a?(Prism::ForwardingParameterNode) ? 99 : least + (ps&.optionals&.size || 0)
      seen[node.name] << [least, most, "#{File.basename(file)}:#{node.location.start_line}"]
    end
    node.compact_child_nodes.each { walk.(_1, mod) }
  end
  walk.(Prism.parse_file(file).value, [])
end
bad = seen.select { |_, l| l.map(&:first).max > l.map { _1[1] }.min }
bad.each { |k, l| puts "#{k}: #{l.map { |a, b, at| "#{at} takes #{a == b ? a : "#{a}..#{b == 99 ? "any" : b}"}" }.join(", ")}" }
# A method written twice in one module: the second is all there is.
again = Hash.new { |h, k| h[k] = [] }
files.each do |file|
  walk = lambda do |node, mod|
    next if node.is_a?(Prism::CallNode) && node.block && (node.name == :new || node.name == :define)
    mod = [*mod, node.constant_path.slice] if node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
    again[[mod.join("::"), node.receiver ? "self.#{node.name}" : node.name]] << "#{File.basename(file)}:#{node.location.start_line}" if node.is_a?(Prism::DefNode) && mod.any?
    node.compact_child_nodes.each { walk.(_1, mod) }
  end
  walk.(Prism.parse_file(file).value, [])
end
again.select! { _2.size > 1 }
again.each { |(m, k), at| puts "#{m}##{k} is written twice: #{at.join(", ")}" }
bad = bad.merge(again)
# One name for the modules of two files would lay the second where the first is.
twice = files.flat_map { |f| File.read(f).scan(/^    prepend (\w+)/).flatten.map { [_1, File.basename(f)] } }.group_by(&:first).select { _2.size > 1 }
twice.each { |m, fs| puts "#{m}: laid over the compiler in #{fs.map(&:last).join(" and ")}" }
bad = bad.merge(twice)
# A method of one name in two modules where the one laid over the other never calls super: the other never runs.
# That is meant where the other only refuses (a nope or a raise and nothing else), or where the comment just above the
# one laid over says so: "In place of ...". The order is Ruby's own, of the compiler as build.rb puts it together.
require_relative "../compiler/build"
trees = Hash.new { |h, f| h[f] = Prism.parse_file(f) }
def_at = lambda do |m|
  file, line = m.source_location
  next unless file
  found = nil
  w = ->(n) { found = n if n.is_a?(Prism::DefNode) && n.name == m.name && n.location.start_line == line; n.compact_child_nodes.each(&w) unless found }
  w.(trees[file].value)
  found && [found, file]
end
calls_super = ->(d) { (w = ->(n) { n.is_a?(Prism::SuperNode) || n.is_a?(Prism::ForwardingSuperNode) || n.compact_child_nodes.any?(&w) }).(d) }
only_refuses = lambda do |d|
  body = d.body.is_a?(Prism::StatementsNode) ? d.body.body : [d.body].compact
  body.size == 1 && body[0].is_a?(Prism::CallNode) && %i[nope raise].include?(body[0].name) && body[0].receiver.nil?
end
said_meant = lambda do |d, file|
  lines = File.readlines(file)
  i = d.location.start_line - 2
  i -= 1 while i >= 0 && lines[i].strip.start_with?("#") && !lines[i].include?("In place of")
  i >= 0 && lines[i].strip.start_with?("#") && lines[i].include?("In place of")
end
chain = Bor::Compiler.ancestors.take_while { _1 != Object }.select { _1.name.to_s.start_with?("Bor::") }
hidden = {}
chain.flat_map { _1.instance_methods(false) + _1.private_instance_methods(false) }.uniq.each do |name|
  owners = chain.select { |m| (m.instance_methods(false) + m.private_instance_methods(false)).include?(name) && m.instance_method(name).owner == m }
  owners.each_cons(2) do |over, under|
    o, u = def_at.(over.instance_method(name)), def_at.(under.instance_method(name))
    # One method put into two modules is one method.
    next if o.nil? || u.nil? || (o[1] == u[1] && o[0].location.start_offset == u[0].location.start_offset)
    next if calls_super.(o[0]) || only_refuses.(u[0]) || said_meant.(o[0], o[1])
    at = ->(x) { "#{File.basename(x[1])}:#{x[0].location.start_line}" }
    hidden[[name, at.(o)]] = true
    puts "#{name}: #{at.(o)} never calls super, so #{at.(u)} never runs"
  end
end
bad = bad.merge(hidden)
puts "#{seen.size} names, #{bad.size} clash"
exit bad.empty?
