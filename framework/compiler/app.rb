require "prism"
require "erubi"
require "json"

module Bor
  # Code the compiler does not cover yet. Always names the place in the app.
  class Unsupported < StandardError
    attr_accessor :at
    def initialize(msg, at = nil) = (super(msg); @at = at)
  end

  Route = Struct.new(:verb, :segs, :controller, :action, :name)
  Column = Struct.new(:name, :type, :null, :default)
  Klass = Struct.new(:name, :parent, :defs, :macros, :privates, :file)
  View = Struct.new(:path, :format, :kind, :ast, :file)

  # Ruby text in, Rails words out: post, posts, Post.
  module Words
    IRREGULAR = { "person" => "people", "child" => "children", "man" => "men", "woman" => "women", "mouse" => "mice" }
    SAME = %w[news series species equipment information money fish sheep]
    module_function
    def plural(w)
      return w if SAME.any? { w.end_with?(_1) }
      IRREGULAR.each { |a, b| return w.sub(/#{a}\z/, b) if w.end_with?(a) }
      case w
      when /(ch|sh|s|x|z)\z/ then "#{w}es"
      when /[^aeiou]y\z/ then "#{w[..-2]}ies"
      else "#{w}s" end
    end
    def singular(w)
      return w if SAME.any? { w.end_with?(_1) }
      IRREGULAR.each { |a, b| return w.sub(/#{b}\z/, a) if w.end_with?(b) }
      case w
      when /ies\z/ then "#{w[..-4]}y"
      when /(ch|sh|ss|x|z|us)es\z/ then w[..-3]
      when /s\z/ then w[..-2]
      else w end
    end
    def camel(w) = w.split("_").map { _1.sub(/\A[a-z]/) { |c| c.upcase } }.join
    def under(w) = w.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
    def human(w) = w.delete_suffix("_id").tr("_", " ").sub(/\A[a-z]/) { |c| c.upcase }
  end

  # config/routes.rb is run, not read: it is Ruby, and any Ruby may be in it.
  class RouteSet
    attr_reader :list
    def initialize = (@list = []; @scope = []; @names = [])
    def self.read(file) = new.tap { |r| r.instance_eval(File.read(file).sub(/\A.*?Rails\.application\.routes\.draw do/m, "").sub(/end\s*\z/, ""), file) }

    %w[get post put patch delete].each do |v|
      define_method(v) do |path = nil, to: nil, as: nil, **o|
        path, to = o.shift if path.nil?
        path = path.to_s
        segs = @scope + path.split("/").reject(&:empty?)
        to ||= @resource ? "#{@resource}##{path[/\w+\z/]}" : segs.reject { _1.start_with?(":") }.last(2).join("#")
        c, a = to.split("#")
        add(v.upcase, segs, c, a, as&.to_s || (@names + [path.tr("/", "_").delete_prefix("_")]).join("_"))
      end
    end
    def root(to: nil, **o) = add("GET", @scope, *(to || o.values.first).split("#"), "root")
    def resources(*names, only: nil, except: nil, **, &block)
      names.each { |n| resourceful(n.to_s, only, except, %w[index create new edit show update destroy], true, &block) }
    end
    def resource(*names, only: nil, except: nil, **, &block)
      names.each { |n| resourceful(n.to_s, only, except, %w[new edit show update destroy create], false, &block) }
    end
    def member(&) = within([":id"], &)
    def collection(&) = within([], &)

    private

    def within(more)
      old, @scope = @scope, @scope[0..-2] + more if more.any? && @scope.last&.start_with?(":")
      yield
    ensure
      @scope = old if old
    end

    def resourceful(n, only, except, all, many, &block)
      acts = all
      acts &= Array(only).map(&:to_s) if only
      acts -= Array(except).map(&:to_s) if except
      one = many ? Words.singular(n) : n
      ctl = many ? n : Words.plural(n)
      pre = @names
      base = @scope + [n]
      item = many ? base + [":id"] : base
      nm = ->(first, w) { ([first] + pre + [w]).compact.join("_") }
      table = { "index" => ["GET", base, nm[nil, n]], "create" => ["POST", base, nm[nil, many ? n : one]], "new" => ["GET", base + ["new"], nm["new", one]],
                "edit" => ["GET", item + ["edit"], nm["edit", one]], "show" => ["GET", item, nm[nil, one]], "destroy" => ["DELETE", item, nm[nil, one]] }
      acts.each do |a|
        if a == "update" then %w[PATCH PUT].each { |v| add(v, item, ctl, a, nm[nil, one]) } else add(*table[a].first(2), ctl, a, table[a][2]) end
      end
      return unless block
      saved = [@scope, @names, @resource]
      @scope, @names, @resource = many ? base + [":#{one}_id"] : base, pre + [one], ctl
      instance_eval(&block)
      @scope, @names, @resource = saved
    end

    def add(verb, segs, controller, action, name) = @list << Route.new(verb, segs, controller, action, name)
  end

  # db/schema.rb is run too.
  class Schema
    attr_reader :tables
    def initialize = @tables = {}
    def self.read(file) = new.tap { |s| s.instance_eval(File.read(file).sub(/\A.*?ActiveRecord::Schema.*? do\n/m, "").sub(/end\s*\z/, ""), file) }
    def create_table(name, id: true, **)
      t = Table.new
      t.columns << Column.new("id", :int, false, nil) unless id == false
      yield t
      @tables[name.to_s] = t.columns
    end
    def add_foreign_key(...) = nil
    class Table
      attr_reader :columns
      def initialize = @columns = []
      TYPES = { string: :str, text: :str, integer: :int, bigint: :int, boolean: :bool, float: :float, datetime: :time, decimal: :decimal, date: :date, json: :json, binary: :binary, time: :clock }
      TYPES.each { |k, t| define_method(k) { |*names, null: true, default: nil, **| names.each { |n| @columns << Column.new(n.to_s, t, null, default) } } }
      def index(...) = nil
      def check_constraint(...) = nil
    end
  end

  # The template language, as Action View compiles it: text, expressions and blocks become three plain calls.
  class Erb < Erubi::Engine
    BLOCK = /((\s|\))do|\{)(\s*\|[^|]*\|)?\s*\Z/
    def initialize(src) = super(src, trim: true, preamble: "", postamble: "", bufvar: "__b", freeze: false)
    private
    def add_text(text) = (@src << "__t(#{text.inspect});#{"\n" * text.count("\n")}" unless text.empty?)
    def add_expression(ind, code)
      word = ind == "==" ? "__r" : "__e"
      @src << (BLOCK.match?(code) ? "#{word} #{code}\n" : "#{word}((#{code}\n));")
    end
    def add_code(code) = (@src << code; @src << ";" unless code.end_with?("\n"))
    def add_postamble(_) = nil
  end

  class App
    attr_reader :dir, :routes, :tables, :classes, :views, :name, :assets, :production

    def initialize(dir)
      @dir = File.expand_path(dir)
      @routes = RouteSet.read(path("config/routes.rb")).list
      @tables = Schema.read(path("db/schema.rb")).tables
      @classes = {}
      %w[app/models app/controllers app/helpers app/controllers/concerns app/models/concerns].each { |d| Dir[path(d, "*.rb")].sort.each { |f| read_class(f) } }
      @views = Dir[path("app/views/**/*.{erb,jbuilder}")].to_h { |f| v = read_view(f); [[v.path, v.format], v] }
      @name = File.read(path("config/application.rb"))[/^module (\w+)/, 1]
      m = path("public/assets/.manifest.json")
      @assets = File.exist?(m) ? JSON.parse(File.read(m)).transform_values { _1.is_a?(Hash) ? _1["digested_path"] : _1 } : {}
      @production = File.read(path("config/environments/production.rb")).gsub(/^\s*#.*$/, "")
    end

    def path(*p) = File.join(@dir, *p)
    def https? = @production.match?(/config\.(assume|force)_ssl = true/)
    def session_name = "_#{Words.under(@name)}_session"
    # Models are known by their table.
    def model?(c) = @classes[c] && @tables.key?(table(c))
    def table(c) = Words.plural(Words.under(c))
    def columns(c) = @tables[table(c)]
    def ancestors(c) = (out = []; while (k = @classes[c]); out << k; c = k.parent; end; out)
    def find_def(c, m) = ancestors(c).each { |k| d = k.defs[m] and return [k, d] } && nil
    def macros(c, *names) = ancestors(c).reverse.flat_map { |k| k.macros.select { names.include?(_1.name) } }

    private

    def parse(src, file, line = 1)
      r = Prism.parse(src, line:)
      wrong = r.errors.reject { _1.type == :invalid_yield } # a layout may yield
      raise Unsupported.new(wrong.first.message, "#{rel(file)}:#{wrong.first.location.start_line}") if wrong.any?
      r.value.statements
    end
    def rel(f) = f.delete_prefix(@dir + "/")

    def read_class(file)
      parse(File.read(file), file).body.each do |n|
        case n
        when Prism::ClassNode, Prism::ModuleNode
          parent = n.is_a?(Prism::ClassNode) ? n.superclass&.slice : nil
          k = Klass.new(n.constant_path.slice, parent, {}, [], [], rel(file))
          hidden = false
          (n.body&.body || []).each do |m|
            case m
            when Prism::DefNode then k.defs[m.name] = m; k.privates << m.name if hidden
            when Prism::CallNode
              if %i[private protected].include?(m.name) then m.arguments ? m.arguments.arguments.each { |a| k.defs[a.name] = a if a.is_a?(Prism::DefNode) } : hidden = true
              else k.macros << m end
            end
          end
          @classes[k.name] = k
        end
      end
    end

    def read_view(f)
      p = f.delete_prefix(path("app/views/"))
      base, format, kind = p.match(/\A(.+?)\.(\w+)\.(erb|jbuilder)\z/).captures
      src = File.read(f)
      View.new(base, format, kind.to_sym, parse(kind == "erb" ? Erb.new(src).src : src, f), rel(f))
    end
  end
end
