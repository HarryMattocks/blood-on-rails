# The ruby command, as far as specs use it: packs a script with what it requires and becomes the engine running it.
require "tmpdir"
require_relative "../pack"

# What a spec has set the umask to is for the engine, not for the files made here.
mask = File.umask(0o022)
first = +""
code = nil
requires = []
while ARGV[0]&.start_with?("-") && ARGV[0] != "-"
  case (flag = ARGV.shift)
  when "--" then break
  when "-e" then code = [code, ARGV.shift].compact.join("\n")
  when "-w", "-W", "-W2" then first << "$VERBOSE = true; "
  when "-W0" then first << "$VERBOSE = nil; "
  when "-W1", "--disable-gems", "--disable=gems", "--disable-gem" then nil
  when "-d" then first << "$DEBUG = true; "
  when /\A-W:no-(\w+)\z/ then first << "Warning[:#{$1}] = false; "
  when /\A-W:(\w+)\z/ then first << "Warning[:#{$1}] = true; "
  when /\A-i(.*)/m then first << "ARGF.inplace_mode = #{$1.dump}; "
  when /\A-r(.*)/m then requires << ($1.empty? ? ARGV.shift : $1)
  when /\A-I(.*)/m then first << "$LOAD_PATH.unshift(#{File.expand_path($1.empty? ? ARGV.shift : $1).dump}); "
  else abort "spec/exe: #{flag} is not supported"
  end
end
requires.each { |name| first << "require #{name.dump}; " }
script = code ? "-e" : ARGV.shift
abort "ruby: No such file or directory -- #{script} (LoadError)" if script && script != "-" && !code && !File.file?(script)
source = code || (script.nil? || script == "-" ? $stdin.read : File.read(script))
script ||= "-"
# The settings go on the first line that is not a comment, so that lines keep their numbers.
first << "$0 = #{script.dump}; " unless script.start_with?("/")
lines = source.lines
at = lines.index { |line| !line.start_with?("#") } || lines.size
lines.insert(at, "") if at == lines.size
lines[at] = first + lines[at]

pack = Pack.new.core
Dir.mktmpdir("exe") do |dir|
  File.write("#{dir}/main", lines.join)
  pack.compile("#{dir}/main", as: script, main: true)
  seen = []
  queue = [[source, script == "-e" ? Dir.pwd : File.dirname(File.expand_path(script))]]
  while (text, from = queue.shift)
    text.b.scan(/\brequire(?:_relative)?\s*\(?\s*['"]([^'"]+)['"]/) do |(name)|
      path = File.expand_path(name.end_with?(".rb") ? name : "#{name}.rb", from)
      next if seen.include?(path) || !File.file?(path)

      seen << path
      pack.compile(path)
      queue << [File.binread(path), File.dirname(path)]
    end
  end
end
# spec.sh removes this directory when the spec file is done.
image = File.join(ENV.fetch("BOR_TMP"), "exe-#{$$}.img")
File.binwrite(image, pack.to_s)
File.umask(mask)
exec("#{ENV.fetch("BOR_OUT")}/rb", image, File.expand_path(script), *ARGV)
