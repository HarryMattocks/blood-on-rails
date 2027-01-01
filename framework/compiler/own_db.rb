module Bor
  # An app's own read-only connection to its SQLite database (`SQLite3::Database.new(path, readonly: true)`), as a
  # class keeps one to see what other processes commit. What may be asked of it is PRAGMA data_version, written out in
  # the source: the count of commits by other connections that this one has seen, so it is only compared on the
  # same connection. It may be closed, and kept between requests; one that does not open, or is asked when closed,
  # is Rails' (where Ruby raises SQLite3::Exception). The file it opens is the app's database: where Ruby has it
  # (`File.expand_path(ActiveRecord::Base.connection_db_config.database)`) is asked at the start.
  module OwnDb
    NIL = V.new(".None", :nil).freeze
    DATA_VERSION = /\A\s*PRAGMA\s+data_version\s*;?\s*\z/i
    def show(t) = t == :own_db ? "a read-only connection to the database" : %i[ar_pool ar_conn].include?(t) ? "the database's connection" : super
    def blood(t) = t == :own_db || t == :ar_pool || t == :ar_conn ? "i64" : super
    def zero(t) = t == :own_db ? zero(:int) : super

    # Whether a transaction of the app's own is open (connection_pool.with_connection(&:transaction_open?),
    # connection.transaction_open?): where the code stands inside transaction do ... end, which the program counts.
    def open_tx = V.new("(cx.w.depth > 0)", :bool)
    def ar_pool_call(_me, n, args, _used)
      b = n.block
      ok = n.name == :with_connection && args.empty? && b.is_a?(Prism::BlockArgumentNode) && b.expression.is_a?(Prism::SymbolNode) && b.expression.unescaped == "transaction_open?"
      ok ? open_tx : nope("`#{n.name}` on the connection pool", n)
    end
    def ar_conn_call(_me, n, args, _used) = (n.name == :transaction_open? && args.empty? && !n.block ? open_tx : nope("`#{n.name}` on the connection", n))
    def class_call(me, n, args, used)
      k = me.type[1]
      if k.is_a?(Class) && k <= ActiveRecord::Base && args.empty? && !n.block && %i[connection_pool connection lease_connection].include?(n.name)
        return V.new("0", n.name == :connection_pool ? :ar_pool : :ar_conn)
      end
      if defined?(SQLite3::Database) && k == SQLite3::Database && n.name == :new
        nope("SQLite3::Database.new other than of a path, read only", n) unless args.size == 2 && read_only?(args[1])
        path = need(settle(expr(args[0])), :new)
        nope("SQLite3::Database.new of #{show(path.type)}", n) unless %i[str safe].include?(path.type)
        return hold("cx.rt.own_open(#{path.code})?", :own_db)
      end
      if k == File && n.name == :expand_path && args.size == 1 && (cls = db_config_of(args[0]))
        i = facts.value(["db_file", cls], "where #{cls}'s database is") or nope("where #{cls}'s database is", n)
        return V.new("cx.facts.text(#{i})", :str)
      end
      super
    end
    def read_only?(a)
      a.is_a?(Prism::KeywordHashNode) && a.elements.size == 1 && (e = a.elements[0]).is_a?(Prism::AssocNode) &&
        e.key.is_a?(Prism::SymbolNode) && e.key.unescaped == "readonly" && e.value.is_a?(Prism::TrueNode)
    end
    # `X.connection_db_config.database` where X is a model class (or ActiveRecord::Base): the class's name.
    def db_config_of(a)
      return nil unless a.is_a?(Prism::CallNode) && a.name == :database && !a.arguments && (c = a.receiver).is_a?(Prism::CallNode) && c.name == :connection_db_config && !c.arguments
      r = c.receiver
      return nil unless r.is_a?(Prism::ConstantReadNode) || r.is_a?(Prism::ConstantPathNode)
      k = Object.const_get(r.slice.delete_prefix("::")) rescue nil
      k.is_a?(Class) && k <= ActiveRecord::Base ? k.name : nil
    end

    # Whether Rails keeps */* among the formats of a browser's request (8.2 does; 8.1 takes such a request for html).
    def keeps_all_formats?
      ActionDispatch::Request.new(Rack::MockRequest.env_for("/", "HTTP_ACCEPT" => "text/html,application/xhtml+xml,*/*;q=0.8")).formats.map(&:to_s).include?("*/*")
    rescue StandardError
      true
    end
    # Where the program opens the database without DATABASE_PATH or DATABASE_URL: the file the app's database.yml names
    # (storage/db/production.sqlite3), as Rails opens it.
    def db_file_default
      cf = ActiveRecord::Base.connection_db_config
      cf.adapter.to_s.start_with?("sqlite") && cf.database.present? ? cf.database.to_s : "storage/production.sqlite3"
    end
    def typed_call(me, n, args, used)
      return super unless me.type == :own_db
      case n.name
      when :get_first_value, :get_first_row, :execute
        sql = args.size == 1 && args[0].is_a?(Prism::StringNode) ? args[0].unescaped : nil
        nope("`#{n.name}` on a read-only connection with SQL that is worked out", n) unless sql
        nope("`#{n.name}` on a read-only connection with SQL of its own (#{sql[0, 40]})", n) unless sql.match?(DATA_VERSION)
        nope("`#{n.name}` of PRAGMA data_version", n) unless n.name == :get_first_value
        hold("cx.rt.own_data_version(#{me.code})?", :int)
      when :close then emit "cx.rt.own_close(#{me.code})"; NIL
      when :closed? then V.new("cx.rt.own_closed(#{me.code})", :bool)
      else nope("`#{n.name}` on a read-only connection", n)
      end
    end
  end
  module Facts::Asks
    module_function
    def db_file(_app, cls) = File.expand_path(Object.const_get(cls).connection_db_config.database.to_s)
  end
  class Compiler
    prepend OwnDb
  end
end
