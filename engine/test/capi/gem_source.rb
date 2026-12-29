# Where `bor build` takes the source of a gem that came compiled. Run with CRuby:
#   ruby test/capi/gem_source.rb | diff - test/capi/gem_source.want
# Two gem sources in folders, one "private" and one "public", both with a gem of the same name and version.
require "tmpdir"
require "digest"
require "rubygems/package"
require_relative "../../extensions"

def gem_file(dir, marker)
  FileUtils.mkdir_p("#{dir}/gems")
  Dir.mktmpdir do |work|
    File.write("#{work}/marker.rb", marker)
    spec = Gem::Specification.new { |s| s.name = "bor_fake"; s.version = "1.0"; s.summary = "x"; s.authors = ["x"]; s.files = ["marker.rb"] }
    Dir.chdir(work) { Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) { Gem::Package.build(spec, true, false, "#{dir}/gems/bor_fake-1.0.gem") } }
  end
  "#{dir}/gems/bor_fake-1.0.gem"
end

def lock(remote, sum = nil)
  text = "GEM\n  remote: #{remote}\n  specs:\n    bor_fake (1.0)\n\nPLATFORMS\n  ruby\n\nDEPENDENCIES\n  bor_fake\n"
  text += "\nCHECKSUMS\n  bor_fake (1.0) sha256=#{sum}\n  bor_fake (1.0-x86_64-linux) sha256=#{"0" * 64}\n" if sum
  text + "\nBUNDLED WITH\n   2.5.22\n"
end

def marker(file) = Gem::Package.new(file).then { |pkg| out = nil; pkg.spec; Dir.mktmpdir { |d| pkg.extract_files(d); out = File.read("#{d}/marker.rb") }; out }

Dir.mktmpdir do |root|
  private_gem = gem_file("#{root}/private", "from the private source")
  gem_file("#{root}/public", "from the public source")
  FileUtils.mkdir_p("#{root}/empty/gems")
  sum = Digest::SHA256.file(private_gem).hexdigest
  into = "#{root}/out"; FileUtils.mkdir_p(into)

  s = Extensions::Sources.new(lock("file://#{root}/private/", sum))
  file, why = s.fetch("bor_fake", "1.0", into)
  puts "named source, right checksum: #{file ? marker(file) : why}; unchecked #{s.unchecked.inspect}"

  s = Extensions::Sources.new(lock("file://#{root}/private/"))
  file, why = s.fetch("bor_fake", "1.0", into)
  puts "named source, no checksum in the lock: #{file ? marker(file) : why}; unchecked #{s.unchecked.inspect}"

  s = Extensions::Sources.new(lock("file://#{root}/public/", sum))
  file, why = s.fetch("bor_fake", "1.0", into)
  puts "another gem under the same name: #{file ? "TAKEN" : why.sub(/is \h+,/, "is ...,").sub(/has \h+\z/, "has ...")}"

  s = Extensions::Sources.new(lock("file://#{root}/empty/", sum))
  file, why = s.fetch("bor_fake", "1.0", into)
  puts "the named source does not have it: #{file ? "TAKEN" : why.sub(root, "ROOT")}"

  file, why = s.fetch("not_in_the_lock", "1.0", into)
  puts "a gem the lock does not name: #{file ? "TAKEN" : why}"

  # What a fetched gem needs only for its build is asked of that gem's source alone.
  quiet = { out: File::NULL, err: File::NULL }
  system(RbConfig.ruby, "-S", "gem", "generate_index", "-d", "#{root}/private", **quiet)
  system(RbConfig.ruby, "-S", "gem", "generate_index", "-d", "#{root}/empty", **quiet)
  need = Gem::Dependency.new("bor_fake", "~> 1.0")
  got, from = Extensions.install_tool(need, ["file://#{root}/private/"], "#{root}/tools")
  puts "a build's own need, from the source that has it: #{got.inspect}, #{File.exist?("#{root}/tools/gems/bor_fake-1.0/marker.rb") && File.read("#{root}/tools/gems/bor_fake-1.0/marker.rb")}; asked #{from.sub(root, "ROOT")}"
  got, from = Extensions.install_tool(need, ["file://#{root}/empty/"], "#{root}/tools2")
  puts "from a source that lacks it: #{got.inspect}; asked #{from.sub(root, "ROOT")}; anything installed: #{Dir["#{root}/tools2/gems/*"].any?}"
end
