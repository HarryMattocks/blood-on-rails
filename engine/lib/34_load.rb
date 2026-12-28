# Finding and running files, after CRuby's load.c. A feature is what `require` was asked for; $LOADED_FEATURES holds the
# paths of those that are in.
$LOAD_PATH = []
$LOADED_FEATURES = []
alias $: $LOAD_PATH
alias $-I $LOAD_PATH
alias $" $LOADED_FEATURES

def $LOAD_PATH.resolve_feature_path(name) = RubyVM::FrozenCore.__resolve(name)

class RubyVM::FrozenCore
  # What the engine has built in. Asking for one of these runs no file.
  @built_in = {}
  @index = {}
  @indexed = []
  @indexed_id = nil
  @indexed_ver = -1
  @indexed_len = -1
  @real = {}
  @reals = {}
  @paths_seen = []
  @paths_id = nil
  @paths_ver = -1
  @paths_len = -1
  @paths = []
  @path_set = {}
  # Path => [thread, those waiting] of the files that are running.
  @running = {}
  @wrapper = nil

  class << self
    attr_reader :built_in

    # The load path at the start: RUBYLIB, then Ruby's own library.
    def __begin(dirs, own)
      @own_dirs = own
      given = (ENV["RUBYLIB"] || "").b.split(":").reject(&:empty?).map { |dir| File.expand_path(dir).force_encoding(Encoding.default_external) }
      $LOAD_PATH.concat(given, dirs)
    end

    def __libdir = @own_dirs[0]

    # The program of the CRuby whose library this is, if it is there.
    def __cruby
      return @cruby if defined?(@cruby)

      path = "#{@own_dirs[0][%r{\A(.*)/lib/ruby/[^/]+\z}, 1]}/bin/ruby"
      @cruby = File.file?(path) ? File.realpath(path) : nil
    end

    # The file extensions.rb compiled for the engine from the same source as one of CRuby's.
    def __ours(path)
      @extensions ||= (ENV["BOR_EXT"] || "").split(":").reject(&:empty?) << File.join(File.dirname(File.readlink("/proc/self/exe")), "ext")
      @extensions.each { |dir| return File.join(dir, path) if File.exist?(File.join(dir, path)) }
      path
    end

    # ---------- the load path ----------

    def __paths
      lp = $LOAD_PATH
      if @paths_fixed && Array === lp && @paths_id == lp.object_id && @paths_ver == lp.__ver && @paths_len == lp.__size
        return @paths
      end
      unless @paths_seen == lp && @paths_fixed
        @paths_fixed = true
        @paths = lp.map do |dir|
          text = File.path(dir)
          @paths_fixed = false if !(String === dir) || !text.start_with?("/")
          dir.freeze if String === dir
          text = File.expand_path(text)
          File.exist?(text) ? File.realpath(text) : text
        end
        @paths_seen = lp.dup
        @path_set = @paths.to_h { |dir| [dir, true] }
      end
      if Array === lp
        @paths_id = lp.object_id
        @paths_ver = lp.__ver
        @paths_len = lp.__size
      end
      @paths
    end

    def __loadable?(path)
      return true if __recorded?(path)

      __file_loadable?(path)
    end

    # The full path of a file named as it is, or nil.
    def __find(name)
      if name.start_with?("/", "~", "./", "../")
        full = File.expand_path(name)
        return __loadable?(full) ? full : nil
      end
      return nil if name.empty?

      paths = __paths
      if !name.include?("..") && !name.include?("./") && !name.include?("//") && !name.end_with?("/.") && name != "."
        i = 0
        n = paths.__size
        while i < n
          dir = paths.__at(i)
          full = dir.bytesize == 1 ? "/#{name}" : "#{dir}/#{name}"
          return full if __loadable?(full)

          i += 1
        end
        return nil
      end
      paths.each do |dir|
        full = File.expand_path(name, dir)
        return full if __loadable?(full)
      end
      nil
    end

    # The path of the name with one of these endings, and which.
    def __find_with(name, kinds)
      if name.start_with?("/", "~", "./", "../")
        full = File.expand_path(name)
        kinds.each { |ext| return [full + ext, ext] if __loadable?(full + ext) }
        return nil
      end
      paths = __paths
      # A .rb anywhere comes before a .so.
      if !name.include?("..") && !name.include?("./") && !name.include?("//") && !name.end_with?("/.") && name != "."
        kinds.each do |ext|
          i = 0
          n = paths.__size
          while i < n
            dir = paths.__at(i)
            full = dir.bytesize == 1 ? "/#{name}#{ext}" : "#{dir}/#{name}#{ext}"
            return [full, ext] if __loadable?(full)

            i += 1
          end
        end
        return nil
      end
      fulls = paths.map { |dir| File.expand_path(name, dir) }
      kinds.each { |ext| fulls.each { |full| return [full + ext, ext] if __loadable?(full + ext) } }
      nil
    end

    # ---------- what is loaded ----------

    def __ext(name)
      at = name.rindex(".")
      at && !name.index("/", at) ? name[at, name.size] : nil
    end

    def __last(name)
      at = name.rindex("/")
      at ? name[at + 1, name.size] : name
    end

    def __enter(feature)
      last = __last(feature)
      (@index[last] ||= []) << feature
      ext = __ext(last)
      (@index[last.delete_suffix(ext)] ||= []) << feature if ext
    end

    def __index
      lf = $LOADED_FEATURES
      if Array === lf && @indexed_id == lf.object_id && @indexed_ver == lf.__ver && @indexed_len == lf.__size
        return @index
      end
      if @indexed == lf
        if Array === lf
          @indexed_id = lf.object_id
          @indexed_ver = lf.__ver
          @indexed_len = lf.__size
        end
        return @index
      end

      @index = {}
      features = lf.dup
      unless features.all?(String)
        features.map! { |f| String === f ? f : String.__given(f) }
        lf.replace(features)
      end
      features.each { |f| __enter(f) }
      @indexed = features
      if Array === lf
        @indexed_id = lf.object_id
        @indexed_ver = lf.__ver
        @indexed_len = lf.__size
      end
      before = @real
      @real = {}
      @reals = {}
      @indexed.each { |f| @reals[@real[f] = before[f] || __real(f)] = true }
      @index
    end

    def __real(path) = path.start_with?("/") && File.exist?(path) ? File.realpath(path) : path

    # Whether a feature is in: :r, :s or :u for one without an extension, or nil. @passing is its path while it runs.
    def __feature?(name, ext, rb, expanded)
      @passing = nil
      base = ext ? name.delete_suffix(ext) : name
      __index[__last(name)]&.each do |f|
        if f.start_with?(base) then rest = f[base.size, f.size]
        else
          next if expanded
          next unless (at = f.rindex("/#{base}"))

          rest = f[at + 1 + base.size, f.size]
          next if rest.include?("/") || (__paths; !@path_set.key?(f[0, at]))

          expanded = true
        end
        if rest.empty?
          next if ext

          return :u
        end
        return :s if (!rb || !ext) && (rest == ".so" || rest == ".o")
        return :r if (rb || !ext) && rest == ".rb"
      end
      return nil if @running.empty?

      hit = @running.key?(name) ? name : nil
      unless hit || expanded || name.start_with?("/")
        __paths
        hit = @running.keys.find do |f|
          (at = f.rindex("/#{base}")) && @path_set.key?(f[0, at]) &&
            (rest = f[at + 1 + base.size, f.size]) && (ext ? rest == ext : rest.empty? || rest == ".rb" || rest == ".so")
        end
      end
      if hit
        @passing = hit
        return ext ? (ext == ".rb" ? :r : :s) : :u
      end
      return nil if ext

      [".rb", ".so"].each do |e|
        next unless @running.key?(name + e)

        @passing = name + e
        return e == ".rb" ? :r : :s
      end
      nil
    end

    # nil if a feature is not in, true if it is, or its path while it is running.
    def __provided(name)
      ext = __ext(name)
      if ext == ".rb" then return __feature?(name, ext, true, false) ? @passing || true : nil
      elsif ext == ".so" || ext == ".o" then return __feature?(name, ext, false, false) ? @passing || true : nil
      end
      __feature?(name, nil, false, false) ? @passing || true : nil
    end

    # What to load for a name: [:r or :s, path], with no path if it is in already, or nil if there is no such file.
    def __search(name, fresh = false)
      ext = __ext(name)
      kind = nil
      if ext == ".rb" || ext == ".so" || ext == ".o"
        rb = ext == ".rb"
        type = rb ? :r : :s
        return [type, @passing] if !fresh && __feature?(name, ext, rb, false)

        path = __find(rb ? name : "#{name.delete_suffix(ext)}.so")
        return [type, !fresh && __feature?(path, __ext(path), rb, true) ? @passing : path] if path
        return nil if rb
      elsif !fresh && (kind = __feature?(name, nil, false, false)) == :r
        return [:r, @passing]
      end
      loading = @passing if kind
      path, ext = __find_with(name, kind == :s ? [".rb"] : [".rb", ".so"])
      if path.nil?
        return [kind, loading] if kind
        return nil if fresh || !(kind = __feature?(name, nil, false, true))

        return [kind, nil]
      end
      return [kind, loading] if ext != ".rb" && kind
      return [ext == ".rb" ? :r : :s, nil] if !fresh && __feature?(path, ext, ext == ".rb", true) && !@passing

      [ext == ".rb" ? :r : :s, path]
    end

    def __resolve(name)
      kind, path = __search(File.path(name), true)
      kind && [kind == :r ? :rb : :so, path]
    end

    # ---------- loading ----------

    # Whether this thread is to run the file. Another that is running it already is waited for.
    def __take(path)
      while (running = @running[path])
        if running[0].equal?(Thread.current)
          if $VERBOSE
            Warning.warn("#{caller(1, 1)&.first&.[](/\A.*:\d+/)}: warning: loading in progress, circular require considered harmful - #{path}\n" +
                          caller(1).map { |line| "\tfrom #{line}\n" }.join)
          end
          return false
        end
        # Its thread is in the process this one was forked from.
        break unless running[0].alive?

        Thread.__wait(running[1], self, nil)
        return false if running[2]
      end
      @running[path] = [Thread.current, [], false]
      true
    end

    def __leave(path, done)
      running = @running.delete(path)
      running[2] = done
      Thread.__wake_one(running[1]) until running[1].empty?
    end

    def __require(name)
      name = File.path(name)
      kind, path = __search(name)
      if kind.nil?
        return __provide_built_in("#{name.delete_suffix(".so")}.so") if __built_in?(name) || __linked_in?(name)

        raise LoadError.__new("cannot load such file -- #{name}", path: name)
      end
      return false if path.nil? || !__take(path)

      done = false
      begin
        real = @real[path] || __real(path)
        if @reals.key?(real)
          done = true
          return false
        end
        __own_file?(path) ? __start_own(path) : __run(kind, path, real)
        done = true
        __provide(path, real)
      ensure
        __leave(path, done)
      end
      true
    end

    # The text of a file that the engine cannot read by itself: a pipe, which other threads may write, or one whose name is not
    # in UTF-8.
    def __text(path)
      path = path.b unless path.ascii_only?
      if File.pipe?(path)
        File.open(path, File::RDONLY | File::NONBLOCK) do |io|
          io.wait_readable
          io.read
        end
      elsif !path.dup.force_encoding("UTF-8").valid_encoding? then File.binread(path)
      end&.force_encoding("UTF-8")
    end

    def __run(kind, path, real)
      return __run_extension(__ours(path)) if kind == :s

      wrapper, @wrapper = @wrapper, nil
      begin
        __run_file(path, nil, __main, __text(path), real).nil? and raise LoadError.__new("cannot load such file -- #{path}", path: path)
        # What a program starts to run more Ruby is this engine too.
        if (me = ENV["BOR_SELF"]) && path == "#{@own_dirs[1]}/rbconfig.rb"
          RbConfig.singleton_class.__send__(:remove_method, :ruby)
          RbConfig.define_singleton_method(:ruby) { me.dup }
        end
      ensure
        @wrapper = wrapper
      end
    end

    # A name that ends in ".so" is only the part of a library that CRuby has in C.
    def __built_in?(name) = @built_in.key?(name) || @built_in.key?(name.delete_suffix(".so").delete_suffix(".rb"))

    # An extension that CRuby has inside its own program, so that no file of CRuby's stands for it: Prism.
    def __linked_in?(name)
      return false if name.empty? || name.start_with?("/", "~", ".")

      name = "#{name.delete_suffix(".so")}.so"
      path = "#{@own_dirs[1]}/#{name}"
      ours = __ours(path)
      return false if ours == path

      @built_in[name] = -> { __run_extension(ours) }
      true
    end

    # One of Ruby's own library files that the engine has built in.
    def __own_file?(path)
      @own_dirs&.any? { |dir| path.start_with?(dir) && path[dir.size] == "/" && __built_in?(path[dir.size + 1, path.size]) } || false
    end

    def __provide_built_in(name)
      return false if __index[name]&.include?(name)

      __start(name)
      __provide(name, name)
      true
    end

    # What a built-in library shows only once it is asked for is a lambda in its place.
    def __start(name)
      name = name.delete_suffix(".so").delete_suffix(".rb") unless @built_in.key?(name)
      start = @built_in[name]
      return unless Proc === start

      @built_in[name] = true
      begin
        start.call
        start = true
      ensure
        @built_in[name] = start
      end
    end

    def __start_own(path)
      @own_dirs.each { |dir| __start(path[dir.size + 1, path.size]) if path.start_with?("#{dir}/") }
    end

    def __provide(path, real)
      raise "$LOADED_FEATURES is frozen; cannot append feature" if $LOADED_FEATURES.frozen?

      __index
      path = path.dup.freeze
      $LOADED_FEATURES << path
      @indexed << path
      if Array === $LOADED_FEATURES
        @indexed_id = $LOADED_FEATURES.object_id
        @indexed_ver = $LOADED_FEATURES.__ver
        @indexed_len = $LOADED_FEATURES.__size
      end
      __enter(path)
      @real[path] = real
      @reals[real] = true
    end

    # What `include` and the like at the top of a file are for: Object, or the module a load is wrapped in.
    def __main_class(method)
      return Object unless @wrapper

      __rb_warn("main.#{method} in the wrapped load is effective only in wrapper module") if $VERBOSE
      @wrapper
    end

    def __load(name, wrap)
      name = File.path(name)
      path = __find(name)
      if path.nil?
        raise LoadError.__new("cannot load such file -- #{name}", path: name) unless __loadable?(name)

        path = name
      end
      was = @wrapper
      begin
        @wrapper = Module === wrap ? wrap : Module.__new if wrap
        me = __main
        me = me.clone.extend(@wrapper) if @wrapper
        __run_file(path, @wrapper, me, __text(path), __real(path)).nil? and raise LoadError.__new("cannot load such file -- #{name}", path: name)
      ensure
        @wrapper = was
      end
      true
    end
  end
end
class << RubyVM::FrozenCore
  # What an extension in C defines, unless the program has something else by that name.
  def __define(name, value)
    if Object.const_defined?(name, false) && value.class != (there = Object.const_get(name, false)).class
      raise TypeError, "#{name} is not a #{value.class.name.downcase} (#{there.class})"
    end
    Object.const_set(name, value)
  end
end
%w[enumerator thread fiber rational complex ruby2_keywords set set/sorted_set monitor fcntl].each { |name| RubyVM::FrozenCore.built_in[name] = true }
%w[enumerator.so thread.rb fiber.so rational.so complex.so ruby2_keywords.rb].each { |name| RubyVM::FrozenCore.__provide(name, name) }

class Module
  def autoload(name, path)
    name = __const_id(name)
    path = File.path(path)
    raise NameError.__new("autoload must be constant name: #{name}", name, receiver: self) unless name.match?(/\A[[:upper:]][[:word:]]*\z/)
    raise ArgumentError, "empty feature name" if path.empty?

    const_added(name) if __autoload(name, path)
    nil
  end

  def autoload?(name, inherit = true)
    entry = __autoload_entry(__const_id(name), inherit) or return nil
    Module.__autoload_needed?(entry) ? Module.__autoload_path(entry) : nil
  end

  def __const_id(name)
    return name if Symbol === name

    String.__given(name).to_sym
  end

  # Whether an entry's file is still to be loaded, or another thread is on it.
  def self.__autoload_needed?(entry)
    mutex = __autoload_mutex(entry)
    return true if mutex&.locked? && !mutex.owned?

    RubyVM::FrozenCore.__provided(__autoload_path(entry)).nil?
  end

  # Load the file of a constant. False if that is done already or going on in this thread.
  def __autoload_run(name, entry)
    path = Module.__autoload_path(entry)
    mutex = Module.__autoload_mutex(entry)
    return false if mutex&.owned?

    raise Ractor::UnsafeError, "require by autoload on non-main Ractor is not supported (#{name})" unless Ractor.__here_only?

    unless mutex&.locked?
      provided = RubyVM::FrozenCore.__provided(path)
      return false if provided == true || (provided && provided == __caller_path)
    end
    Module.__send__(:__autoload_mutex=, entry, mutex = Mutex.__new) unless mutex
    mutex.synchronize do
      begin
        Module.__autoload_by(entry, true)
        Module.__autoload_apply(entry) if __main.__send__(:require, path)
      ensure
        Module.__autoload_by(entry, false)
      end
      unless __autoload_done(name) || !$VERBOSE
        warn("Expected #{path} to define #{"#{self}::" unless equal?(Object)}#{name} but it didn't", uplevel: 0)
      end
    end
    true
  end
end

module Kernel
  private

  def require(name) = RubyVM::FrozenCore.__require(name)
  def load(name, wrap = false) = RubyVM::FrozenCore.__load(name, wrap)

  def require_relative(name)
    from = __caller_path
    raise LoadError, "cannot infer basepath" if from.nil?

    RubyVM::FrozenCore.__require(File.expand_path(File.path(name), File.dirname(File.exist?(from) ? File.realpath(from) : from)))
  end

  def autoload(name, path) = __cbase.autoload(name, path)
  def autoload?(name, inherit = true) = __cbase.autoload?(name, inherit)
end
