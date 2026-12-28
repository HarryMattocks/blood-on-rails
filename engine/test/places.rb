# Names and paths of code in evals and links, methods counted by Coverage, and how deep fibers go.
def m
  [1].each do
    b = binding
    b.local_variable_set(:one, 1)
    p b.eval("caller_locations(0)[0]").label
    b.local_variable_set(:two, 2)
    p b.eval("proc { caller_locations(0)[0].label }.call"), b.eval("raise 'x' rescue $!.backtrace[0]")
  end
end
m
require "tmpdir"
require "coverage"
Dir.mktmpdir do |dir|
  dir = File.realpath(dir)
  File.write("#{dir}/real.rb", "File.unlink(__FILE__); $seen = [File.basename(__FILE__), File.basename(caller_locations(0)[0].absolute_path)]\n")
  File.symlink("#{dir}/real.rb", "#{dir}/link.rb")
  load "#{dir}/link.rb"
  p $seen
  File.write("#{dir}/cover.rb", <<~RUBY)
    class Original
      def original; end
      alias other original
      define_method(:same, instance_method(:original))
    end
    class Renamed < Original
      define_method(:renamed, instance_method(:original))
    end
    Renamed.new.renamed
    Original.new.other
    Original.new.same
  RUBY
  Coverage.start(methods: true)
  load "#{dir}/cover.rb"
  p Coverage.result.values[0][:methods].sort_by { |k, _| k[0].name }
end
