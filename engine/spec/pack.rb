# Packs a ruby/spec file with everything it requires, and the small mspec in place of the real one.
require_relative "../pack"

out, file = ARGV
helper = File.join(ENV.fetch("BOR_SPECS"), "spec_helper.rb")
pack = Pack.new.core
pack.compile(File.expand_path("mspec.rb", __dir__), as: helper)
seen = [helper]
queue = [file]
while (path = queue.shift)
  next if seen.include?(path) || !File.file?(path)

  seen << path
  pack.compile(path, main: path == file)
  File.read(path).scan(/^\s*require_relative\s*\(?\s*['"]([^'"]+)['"]/) do |(name)|
    queue << File.expand_path(name.end_with?(".rb") ? name : "#{name}.rb", File.dirname(path))
  end
end
File.binwrite(out, pack.to_s)
