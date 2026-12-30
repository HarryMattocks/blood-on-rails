module Bor
  # A session store of the app's own that is Rails' cookie store with one rule more: the cookie is written only when
  # the session's data changed, or on renew or drop. Its two methods are read where they are written and must say
  # exactly that; a store that does anything else keeps the app with Ruby.
  module QuietStore
    LOAD = /\Asuper\.tap\{\|_\w*,(\w+)\|(\w+)\.set_header\((\w+),\1\.deep_dup\)\}\z/
    COMMIT = /\Asuper&&\((\w+)\[:renew\]\|\|\1\[:drop\]\|\|(.+)\)\z/
    CHANGED = /\A!(\w+)\.has_header\?\((\w+)\)\|\|(\w+)\.to_hash\.compact!=\1\.get_header\(\2\)\.to_h\.compact\z/

    def self.klass
      m = Rails.application.middleware.find { _1.klass.is_a?(Class) && _1.klass < ActionDispatch::Session::CookieStore } or return nil
      m.klass
    end
    # The class, when it is such a store and nothing more.
    def self.of
      k = klass or return nil
      return nil unless k.superclass == ActionDispatch::Session::CookieStore && k.singleton_methods(false).empty?
      own = k.instance_methods(false) + k.private_instance_methods(false)
      return nil unless own.include?(:load_session) && own.include?(:commit_session?) && (own - %i[load_session commit_session? changed?]).empty?
      body = lambda do |name|
        file, line = k.instance_method(name).source_location
        node = Prism.parse_file(file).value
        found = nil
        look = ->(x) { found = x if x.is_a?(Prism::DefNode) && x.name == name && x.location.start_line == line; x.compact_child_nodes.each(&look) }
        look.(node)
        found && [found, found.body&.slice.to_s.gsub(/\s+/, "")]
      end
      load, text = body.(:load_session)
      return nil unless load && load.parameters&.requireds&.size == 1 && (l = text.match(LOAD)) && l[2] == load.parameters.requireds[0].name.to_s
      commit, text = body.(:commit_session?)
      names = commit&.parameters&.requireds&.map { _1.name.to_s }
      return nil unless names&.size == 3 && (c = text.match(COMMIT)) && c[1] == names[2]
      rest = c[2]
      if own.include?(:changed?) && rest == "changed?(#{names[0]},#{names[1]})"
        ch, rest = body.(:changed?)
        names = ch&.parameters&.requireds&.map { _1.name.to_s }
        return nil unless names&.size == 2
      end
      d = rest.match(CHANGED)
      return nil unless d && d[1] == names[0] && d[3] == names[1] && d[2] == l[3]
      # The header it remembers under is a name of its own that nobody else reads.
      key = (k.const_get(l[3]) rescue nil)
      return nil unless key.is_a?(String) && !key.start_with?("HTTP_", "rack.", "action_")
      k
    end
  end
  class App
    prepend(Module.new do
      def cookie_sessions? = super || !QuietStore.of.nil?
      def stack
        @quiet_stack ||= begin
          k = QuietStore.of
          k ? super.map { |e| e.klass.equal?(k) ? e.dup.tap { _1.name = "ActionDispatch::Session::CookieStore" } : e } : super
        end
      end
    end)
  end
  class Facts
    module Asks
      def self.quiet_store(_app) = QuietStore.of&.name
    end
  end
  module Quiet
    def around(table, blocked = nil)
      facts.same(["quiet_store"], "the session store")
      super
    end
    def main_for(main) = QuietStore.of ? super.sub("r.kinds = %KINDS%") { "r.kinds = %KINDS%\nr.quiet = true" } : super
  end
  class Compiler
    prepend Quiet
  end
end
