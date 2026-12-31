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
puts "#{seen.size} names, #{bad.size} clash"
exit bad.empty?
