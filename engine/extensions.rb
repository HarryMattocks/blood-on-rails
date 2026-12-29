# frozen_string_literal: true

# Compiles C extensions, unchanged, for the engine: against include/ and the C API library instead of CRuby's.
#
#   ruby extensions.rb OUT ruby SOURCE [NAME...]   the ones that come with Ruby, from an unpacked release of it
#   ruby extensions.rb OUT gems [NAME...]          those of the installed gems (NAME or NAME-VERSION)
#   ruby extensions.rb OUT bundle [Gemfile.lock]   those of the gems an app is locked to
#
# Each result goes to OUT/ext followed by the path of the file it stands for, which is where the engine looks when a program
# asks for CRuby's file. OUT holds bor_capi.so (capi_build.sh). The extension's own extconf.rb runs, in CRuby, with an RbConfig
# that leads to our headers and library, so what it finds out is true of the engine.
require "fileutils"
require "rbconfig"
require "rubygems"
require "etc"
require "rubygems/package"

class Extensions
  HERE = __dir__

  # Where the source of a gem that came compiled is fetched from: the source its Gemfile.lock names for it, and no other.
  # A same-named gem on the public index must never stand in for one from a private source.
  class Sources
    attr_reader :unchecked

    def initialize(lock)
      require "bundler"
      require "digest"
      require "rubygems/remote_fetcher"
      @remotes = {}
      Bundler::LockfileParser.new(lock).specs.each do |spec|
        @remotes[spec.name] = spec.source.remotes.map(&:to_s) if spec.source.respond_to?(:remotes)
      end
      # The lockfile's own section, where Bundler wrote one: `name (version) sha256=...`, with the platform after the
      # version for the compiled ones. The source gem is the entry without a platform.
      @sums = lock[/^CHECKSUMS\n(.*?)(?=^\S|\z)/m, 1].to_s.scan(/^  (\S+) \(([^)]+)\) sha256=(\h{64})$/).to_h { |n, v, sum| ["#{n}-#{v}", sum] }
      @unchecked = []
    end

    def known?(name) = @remotes.key?(name)

    def remotes(name) = @remotes[name] || []

    # The file, or nil and the reason.
    def fetch(name, version, into)
      full = "#{name}-#{version}"
      remotes = @remotes[name]
      return [nil, "Gemfile.lock names no gem source for it"] if remotes.nil? || remotes.empty?

      data = nil
      remotes.each do |remote|
        uri = Gem::URI.join(remote.end_with?("/") ? remote : "#{remote}/", "gems/#{full}.gem")
        user = Bundler.settings.credentials_for(Gem::URI(remote)) if uri.userinfo.nil? && uri.scheme != "file"
        uri.userinfo = user if user
        data = begin
          uri.scheme == "file" ? File.binread(Gem::URI::DEFAULT_PARSER.unescape(uri.path)) : Gem::RemoteFetcher.fetcher.fetch_path(uri)
        rescue Gem::RemoteFetcher::FetchError, SystemCallError
          nil
        end
        break if data
      end
      return [nil, "#{remotes.join(", ")} has no #{full}.gem, and no other source is asked"] unless data

      sum = Digest::SHA256.hexdigest(data)
      want = @sums[full]
      return [nil, "the checksum of #{full}.gem is #{sum}, and Gemfile.lock has #{want}"] if want && want != sum

      @unchecked << full unless want
      file = File.join(into, "#{full}.gem")
      File.binwrite(file, data)
      [file, nil]
    end
  end
  SETUP = File.join(HERE, "extension_setup.rb")
  # Those of Ruby that are not built from its source: the engine has them itself, or they look inside CRuby.
  OWN = %w[continuation coverage etc fcntl io/console/size io/wait io/nonblock monitor objspace pathname pty ripper
           rubyvm socket stringio strscan win32 win32ole -test-].freeze

  # Installs into `tools` a gem that only a build needs, asking the given gem sources and no other (with none given,
  # the gem command's own). Returns its name and version, or nil, and where it was asked for.
  def self.install_tool(need, remotes, tools)
    only = remotes.empty? ? [] : ["--clear-sources", *remotes.flat_map { |remote| ["--source", remote] }]
    from_where = remotes.empty? ? "the gem command's own sources" : remotes.join(", ")
    ok = system({ "GEM_PATH" => tools }, RbConfig.ruby, "-S", "gem", "install", need.name, "-v", need.requirement.to_s, "--install-dir", tools,
      "--no-document", *only, out: File::NULL, err: File::NULL)
    [ok ? Dir["#{tools}/gems/#{need.name}-[0-9]*"].map { |dir| File.basename(dir) }.max : nil, from_where]
  end

  def initialize(out)
    @out = File.expand_path(out)
    @library = "#{@out}/bor_capi.so"
    abort "no #{@library}: run capi_build.sh first" unless File.exist?(@library)
    @tools = "#{@out}/source/tools"
    @failed = []
    @jobs = Queue.new
    @sources = nil
    @tools_from = []
  end

  def ruby(source, names)
    ext = File.join(File.expand_path(source), "ext")
    arch = RbConfig::CONFIG["rubyarchdir"]
    all = Dir["#{ext}/**/extconf.rb"].map { |file| File.dirname(file).delete_prefix("#{ext}/") }.sort
    all.reject! { |name| OWN.any? { |own| name == own || name.start_with?("#{own}/") } }
    all.select! { |name| names.any? { |n| name == n || name.start_with?("#{n}/") } } unless names.empty?
    # Some are made with the tools of Ruby's own build.
    all.each { |name| build("#{ext}/#{name}", "ruby/#{name}", [arch], "BOR_RUBY_SOURCE" => File.expand_path(source)) }
    # Those with an extconf.rb of our own.
    Dir["#{HERE}/ext/*/extconf.rb"].map { |file| File.basename(File.dirname(file)) }.sort.each do |name|
      build("#{HERE}/ext/#{name}", "ruby/#{name}", [arch], "BOR_RUBY_SOURCE" => File.expand_path(source)) if names.empty? || names.include?(name)
    end
  end

  def gems(names)
    # Default gems are part of Ruby and come without their source.
    specs = Gem::Specification.select { |spec| spec.extensions.any? && !spec.default_gem? }
    specs.select! { |spec| names.include?(spec.name) || names.include?(spec.full_name) } unless names.empty?
    specs.sort_by(&:full_name).each do |spec|
      spec.extensions.each do |file|
        next unless file.end_with?("extconf.rb")

        from = File.join(spec.full_gem_path, File.dirname(file))
        places = [spec.extension_dir, *spec.require_paths.map { |dir| File.expand_path(dir, spec.full_gem_path) }].uniq
        build(from, "#{spec.full_name}/#{File.dirname(file)}", places)
      end
    end
    Gem::Specification.each { |spec| binary(spec) if names.empty? || names.include?(spec.name) || names.include?(spec.full_name) }
  end

  def bundle(lock)
    require "bundler"
    # Gems may be in a folder of the app's own.
    ENV["BUNDLE_GEMFILE"] ||= File.join(File.dirname(File.expand_path(lock)), "Gemfile")
    Gem.use_paths(Bundler.bundle_path.to_s, [*Gem.path, Bundler.bundle_path.to_s].uniq)
    wanted = Bundler::LockfileParser.new(File.read(lock)).specs.map(&:full_name)
    @sources = Sources.new(File.read(lock))
    here = Gem::Specification.map(&:full_name) & wanted
    abort "none of the gems in #{lock} are installed: run bundle install first" if here.empty? && wanted.any?
    gems(here)
  end

  # Several at a time: some gems bring large libraries. BOR_JOBS says how many.
  def finish
    many = (ENV["BOR_JOBS"] || (Etc.nprocessors / 3).clamp(1, 4)).to_i
    @jobs.close
    Array.new(many) { Thread.new { while (job = @jobs.pop) do compile(*job) end } }.each(&:join)
    if @sources && @sources.unchecked.any?
      puts "fetched without a checksum in Gemfile.lock to check against: #{@sources.unchecked.join(" ")}"
    end
    puts "installed for the build only, not named in Gemfile.lock: #{@tools_from.uniq.join("; ")}" if @tools_from.any?
    puts @failed.empty? ? "all built" : "failed: #{@failed.join(" ")}"
    exit @failed.empty?
  end

  private

  # A gem that came compiled: the source of the same version is fetched, and what comes out stands for the files it has.
  def binary(spec)
    return if spec.platform == Gem::Platform::RUBY || spec.extensions.any?

    shipped = Dir["#{spec.full_gem_path}/{#{spec.require_paths.join(",")}}/**/*.so"]
    # One for each version of Ruby: ours is wanted.
    versions = shipped.select { |path| path =~ %r{/\d+\.\d+/[^/]+\z} }
    shipped -= versions.reject { |path| path.include?("/#{RbConfig::CONFIG["ruby_version"][/\A\d+\.\d+/]}/") }
    return if shipped.empty?

    name = "#{spec.name}-#{spec.version}"
    source = "#{@out}/source/#{name}"
    unless File.directory?(source)
      FileUtils.mkdir_p("#{@out}/source")
      gem = "#{source}.gem"
      unless File.exist?(gem)
        # With a Gemfile.lock: from the source it names for this gem, checked against its checksum, or not at all.
        # Without one (`extensions.rb OUT gems`) there is nothing to go by but the gem command's own sources.
        if @sources
          _, why = @sources.fetch(spec.name, spec.version.to_s, "#{@out}/source")
        else
          why = "no source gem" unless system(RbConfig.ruby, "-S", "gem", "fetch", spec.name, "-v", spec.version.to_s, "--platform", "ruby",
            chdir: "#{@out}/source", out: File::NULL, err: File::NULL)
        end
        if why
          puts "FAILED #{name}: #{why}"
          return @failed << name
        end
      end
      Gem::Package.new(gem).extract_files(source)
    end
    from = Gem::Package.new("#{source}.gem").spec
    # What only the build needs goes beside it, not among the program's gems.
    from.runtime_dependencies.each do |need|
      next if Gem::Specification.any? { |have| have.name == need.name && need.requirement.satisfied_by?(have.version) }

      # A gem the build of this one needs and the program does not (mini_portile2): Gemfile.lock does not name it.
      got, from_where = self.class.install_tool(need, @sources ? @sources.remotes(spec.name) : [], @tools)
      if got then @tools_from << "#{got} from #{from_where}" else puts "cannot install #{need} from #{from_where}" end
    end
    from.extensions.each do |file|
      next unless file.end_with?("extconf.rb")

      build("#{source}/#{File.dirname(file)}", "#{name}/#{File.dirname(file)}", shipped)
    end
  end

  # Compile in a copy, then put each result where every copy of CRuby's file is: under one of the places, or a place itself.
  def build(*job) = @jobs << job

  def compile(from, name, places, more = {})
    work = "#{@out}/build/#{name}"
    log = "#{work}.log"
    done = "#{work}/done"
    return if File.exist?(done) && File.mtime(done) >= File.mtime(@library) && !ENV["BOR_AGAIN"]
    FileUtils.rm_rf(work)
    FileUtils.mkdir_p(work)
    into = "#{work}/installed"
    env = { "BOR_CAPI" => @library, "BOR_INCLUDE" => "#{HERE}/include", "RUBYOPT" => nil, "MAKEFLAGS" => nil,
      "GEM_PATH" => [*Gem.path, @tools].join(":"), **more }
    tools = more["BOR_RUBY_SOURCE"] ? ["top_srcdir=#{more["BOR_RUBY_SOURCE"]}"] : []
    ok = File.open(log, "w") do |out|
      how = { chdir: work, out: out, err: out }
      system(env, RbConfig.ruby, "-W0", "-r#{SETUP}", "#{from}/extconf.rb", **how) && File.exist?("#{work}/Makefile") &&
        system(env, "make", "-j3", *tools, **how) &&
        system(env, "make", "install", "sitearchdir=#{into}", "sitelibdir=#{into}/lib", *tools, **how)
    end
    made = Dir["#{into}/**/*.so"]
    # Some have only parts that are extensions of their own.
    return if ok && made.empty? && Dir["#{from}/*.{c,cc,cpp,cxx,m,S}"].empty?

    if !ok || made.empty?
      why = File.readlines(log).grep(/error|undefined|not found|missing|Error/i).first(4)
      puts "FAILED #{name} (#{log})", why.map { |line| "    #{line}" }
      @failed << name
      return
    end
    made.each do |file|
      rest = file.delete_prefix("#{into}/")
      found = places.flat_map { |place| place.end_with?(".so") ? (File.basename(place) == File.basename(rest) ? place : []) : File.join(place, rest) }
      found.select! { |path| File.exist?(path) }
      found = [File.join(places[0], rest)] if found.empty?
      found.each do |path|
        to = File.join(@out, "ext", path)
        FileUtils.mkdir_p(File.dirname(to))
        FileUtils.cp(file, "#{to}.new")
        File.rename("#{to}.new", to)
      end
    end
    FileUtils.touch(done)
    puts "built #{name}: #{made.map { |f| f.delete_prefix("#{into}/") }.join(" ")}"
  end
end

if $PROGRAM_NAME == __FILE__
  out, what, *rest = ARGV
  abort File.foreach(__FILE__).drop(2).take_while { |line| line.start_with?("#") }.join if out.nil? || !%w[ruby gems bundle].include?(what)
  work = Extensions.new(out)
  case what
  when "ruby" then work.ruby(rest.shift || abort("where is Ruby's source?"), rest)
  when "gems" then work.gems(rest)
  else work.bundle(rest[0] || "Gemfile.lock")
  end
  work.finish
end
