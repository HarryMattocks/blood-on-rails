# frozen_string_literal: true
module Bor
  # The indexes db/schema.rb names: a build has no database to ask which columns an index is on.
  class SchemaIndexes
    Index = Struct.new(:table, :name, :columns, :unique, :where)
    attr_reader :found
    def initialize = @found = []
    def self.read(file) = new.tap { |s| s.instance_eval(File.read(file).sub(/\A.*?ActiveRecord::Schema.*? do\n/m, "").sub(/end\s*\z/, ""), file) }.found
    def create_table(name, **)
      yield Table.new(self, name.to_s)
    end
    def add_index(table, columns, name: nil, unique: false, where: nil, **) = note(table.to_s, columns, name, unique, where)
    def note(table, columns, name, unique, where) = @found << Index.new(table, name&.to_s, columns, unique, where)
    def method_missing(*, **) = nil
    def respond_to_missing?(*) = true
    class Table
      def initialize(all, name) = (@all, @name = all, name)
      def index(columns, name: nil, unique: false, where: nil, **) = @all.note(@name, columns, name, unique, where)
      def method_missing(*, **) = nil
      def respond_to_missing?(*) = true
    end
  end

  # Rows written past the model: insert, insert_all, upsert and upsert_all of rows that are written out, as Rails
  # writes them in one statement. No validations, no callbacks; the times the rows do not give are the database's
  # own "now", as Rails fills them. A row that would break a unique index is skipped (insert) or, for an upsert
  # with `on_duplicate: Arel.sql("...")`, changed as that SQL says; `unique_by:` names the index (or its columns)
  # that decides it. An upsert that is left to change every column itself is Rails' to write.
  module Upserts
    NOW = { true => "CURRENT_TIMESTAMP", false => "STRFTIME('%Y-%m-%d %H:%M:%f', 'NOW')" }.freeze
    def insert_rows(me, n, args)
      c = me.type[1]
      all = %i[insert_all upsert_all].include?(n.name)
      return super unless %i[insert insert_all upsert upsert_all].include?(n.name) && n.block.nil? && of_the_model?(n) && args.size.between?(1, 2)
      hash = ->(x) { x.is_a?(Prism::HashNode) || x.is_a?(Prism::KeywordHashNode) }
      nodes = all ? (args[0].is_a?(Prism::ArrayNode) && args[0].elements.any? && args[0].elements.all?(&hash) ? args[0].elements : nil) : (hash.(args[0]) ? [args[0]] : nil)
      return super unless nodes && (args.size == 1 || args[1].is_a?(Prism::KeywordHashNode))
      # (one hash after `insert` with nothing else is the row; names that are options stand in a second one)
      o = args[1] ? expr(args[1]).lit : {}
      nope("#{n.name} with #{(o.keys - %i[unique_by on_duplicate]).join(", ")}", n) unless o.is_a?(Hash) && (o.keys - %i[unique_by on_duplicate]).empty?
      rows = nodes.map { |x| h = expr(x); h.type == :options && h.lit.is_a?(Hash) && h.lit.any? && h.lit.values.none? { maybe(_1) } ? h.lit : (return super) }
      names = rows[0].keys.map(&:to_s)
      nope("#{n.name} of rows that do not name the same columns", n) unless rows.all? { _1.keys.map(&:to_s).sort == names.sort }
      given = names.map do |k|
        col = cols(c).find { _1.name == k } or nope("#{n.name} of #{k}, which is no column of #{c} the compiler writes", n)
        nope("#{n.name} of #{k}, a #{show(col_type(c, col))}", n) if col.type.is_a?(Array) || col.type == :json
        col
      end
      stamps = @app.model(c).record_timestamps ? %w[created_at created_on updated_at updated_on].select { |s| @app.columns(c).any? { _1.name == s } } - names : []
      tail = conflict_sql(c, n, o)
      vals = rows.flat_map { |r| given.map { |col| x = settle(r[col.name.to_sym] || r[col.name]); x = of_column_kind(col, col_type(c, col), x, n) if any?(x.type); x.type == :nil ? "rt.Bind.Null" : bind(for_column(c, col, x, n)) } }
      sql = lambda do |pg|
        tuple = "(#{(given.map { "?" } + stamps.map { NOW[pg] }).join(", ")})"
        "INSERT INTO #{tq(c)} (#{(names + stamps).map { "\"#{_1}\"" }.join(", ")}) VALUES #{([tuple] * rows.size).join(", ")} #{tail}"
      end
      st = tmp
      emit "cx.rt.writes()?"
      emit "let #{st}: u64 = cx.rt.sql(if cx.rt.pg { #{text(sql.(true))} } else { #{text(sql.(false))} })?"
      vals.each_with_index { |b, i| emit "cx.rt.bind(#{st}, #{i + 1}, #{b})" }
      emit "cx.rt.run(#{st})?"
      emit "cx.w.wrote += 1"
      V.new("true", :row_written)
    end
    # One of several kinds: nil, or what the column holds; anything else Rails casts.
    def of_column_kind(col, t, x, n)
      fan(held(x)) do |y|
        next Compiler::NIL if y.type == :nil
        y.type == t || (t == :str && %i[safe sym].include?(y.type)) ? V.new(y.code, t) : nope("#{n.name} of #{col.name} given #{show(y.type)}", n)
      end
    end
    # Asked of the model itself (Tally.insert_all, or insert_all in a method of the model's own): asked of a query,
    # Rails writes what the query says into each row as well.
    def of_the_model?(n) = n.receiver.nil? || n.receiver.is_a?(Prism::SelfNode) || n.receiver.is_a?(Prism::ConstantReadNode) || n.receiver.is_a?(Prism::ConstantPathNode)
    # What stands after the rows: which rows count as there already, and what is done with one that is.
    def conflict_sql(c, n, o)
      upsert = %i[upsert upsert_all].include?(n.name)
      dup = o[:on_duplicate]
      nope("#{n.name} with on_duplicate:", n) if dup && !upsert
      target = o[:unique_by] ? unique_target(c, o[:unique_by], n) : upsert ? (cols(c).any? { _1.name == "id" } ? "(\"id\")" : nope("#{n.name} into a table without an id", n)) : nil
      return "ON CONFLICT #{target}#{" " if target}DO NOTHING" if !upsert || (dup && dup.lit == :skip)
      nope("#{n.name} that changes every column of a row that is there (no on_duplicate: Arel.sql(...))", n) unless dup && dup.type == :sql && dup.lit.is_a?(String) && !dup.lit.include?("?")
      "ON CONFLICT #{target} DO UPDATE SET #{dup.lit}"
    end
    def unique_target(c, by, n)
      want = by.lit.is_a?(Array) ? by.lit.map { _1.is_a?(V) ? _1.lit.to_s : _1.to_s } : by.lit.is_a?(Symbol) || by.lit.is_a?(String) ? by.lit.to_s : nope("unique_by: that is worked out", n)
      @schema_indexes ||= (f = File.join(@app.dir, "db/schema.rb")) && File.file?(f) ? SchemaIndexes.read(f) : []
      mine = @schema_indexes.select { _1.table == @app.table(c) && _1.unique && _1.columns.is_a?(Array) }
      i = mine.find { |x| want.is_a?(String) ? (x.name == want || x.columns.map(&:to_s) == [want]) : x.columns.map(&:to_s).sort == want.sort }
      i or nope("unique_by: #{want.inspect}, which names no unique index of #{@app.table(c)} in db/schema.rb", n)
      "(#{i.columns.map { "\"#{_1}\"" }.join(",")})#{" WHERE #{i.where}" if i.where}"
    end
  end
  class Compiler
    prepend Upserts
  end
end
