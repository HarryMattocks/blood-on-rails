module Bor
  # The order of a record's attributes, as Active Model keeps them: what to_json, render json:, attributes and their
  # kin list. A record read from the database has them lazily, in the order of its columns, until a save applies its
  # changes (changes_applied rebuilds them): from then on they stand in the order they were first touched, the rest
  # after them in the order of the columns. Touched is written (even with the same value), or asked whether it changed
  # or what it was; asking whether anything changed asks each in turn up to the first that did, and a save asks all of
  # them after its before_save callbacks. A new record has them in the order of its columns, always.
  #
  # Each record row has `ord` (its list in the runtime, writes.blood ord_*) and `ofix`: 0 lazy, 1 fixed by a save, 2 a
  # new record's, 3 not known here (then a whole record is Rails' to write).
  module Orders
    def touched(me, cols)
      a = row(me)
      emit "if #{a}.saved && #{a}.ofix == 0 { #{cols.map { "#{a}.ord = cx.rt.ord_note(#{a}.ord, #{_1})" }.join("\n")} }"
    end
    # Every setter: written is touched, even where the value is the same.
    def write_set(c, name, col)
      out = super
      at = "#{pool(c)}[me.to_u64()]"
      out.insert(1, "if #{at}.saved && #{at}.ofix == 0 { #{at}.ord = cx.rt.ord_note(#{at}.ord, #{bit(c, col)}) }")
      out
    end
    # A uniqueness validation of a record that is there asks whether each attribute changed (or is nil) until one did;
    # where none did, Rails asks for the id only when no unique index covers them, which a build cannot know.
    def unique_order(c, attr, o, me)
      a = row(me)
      return touched(me, [bit(c, "id")]) if o[:conditions] || o.key?(:case_sensitive)
      names = [*Array(o[:scope]).map(&:to_s), attr]
      ks = names.map { |nm| cols(c).find { _1.name == nm } }
      return emit("if #{a}.saved && #{a}.ofix == 0 { #{a}.ofix = 3 }") if ks.any?(&:nil?)
      emit "if #{a}.saved && #{a}.ofix == 0 {"
      emit "let need = false"
      d = hold("#{w_dirty(c)}(mut cx, #{me.code})?", :mask)
      ks.each { |k| emit "if !need { #{a}.ord = cx.rt.ord_note(#{a}.ord, #{bit(c, k.name)})\nneed = #{d.code}.has(#{bit(c, k.name)}) || #{a}.c_#{k.name} is .None }" }
      emit "if need { #{a}.ord = cx.rt.ord_note(#{a}.ord, #{bit(c, "id")}) } else { #{a}.ofix = 3 }"
      emit "}"
    end

    ASKED_ONE = [/\A(\w+)_changed\?\z/, /\Awill_save_change_to_(\w+)\?\z/, /\A(\w+)_was\z/, /\A(\w+)_in_database\z/, /\A(\w+)_change\z/, /\A(\w+)_change_to_be_saved\z/, /\A(\w+)_will_change!\z/, /\Arestore_(\w+)!\z/, /\A(\w+)_for_database\z/, /\A(\w+)_before_type_cast\z/, /\A(\w+)_came_from_user\?\z/].freeze
    ASKED_NAMED = %w[read_attribute_before_type_cast attribute_for_database attribute_changed? will_save_change_to_attribute? attribute_was attribute_in_database attribute_change_to_be_saved attribute_will_change! restore_attribute! clear_attribute_change].freeze
    ASKED_ALL = %w[changes changes_to_save changed changed_attributes changed_attribute_names_to_save attributes attributes_in_database restore_attributes].freeze
    ASKED_ANY = %w[changed? has_changes_to_save?].freeze
    # Written whole by a list of its attributes, which only json() follows: elsewhere a record whose order is fixed or
    # unknown is Rails' to write.
    LISTED = %w[attributes serializable_hash as_json to_json inspect attribute_names attribute_names_for_serialization attributes_before_type_cast to_xml].freeze
    def obj_call(me, n, args, used)
      return super unless me.type.is_a?(Array) && me.type[0] == :obj && (@app.model(me.type[1]) rescue nil)
      c = me.type[1]
      name = n.name.to_s
      unless @app.find_def(c, n.name)
        ks = cols(c)
        if (m = ASKED_ONE.lazy.filter_map { name.match(_1) }.first) && (k = ks.find { _1.name == m[1] })
          touched(held(me), [bit(c, k.name)])
        # published? of an enum compares status_for_database.
        elsif args.empty? && name.end_with?("?") && (e = @app.enum_word(c, name.chomp("?"))) && ks.any? { _1.name == e[0] }
          touched(held(me), [bit(c, e[0])])
        elsif ASKED_NAMED.include?(name) && args.any? && (w = expr(args[0]).lit) && (k = ks.find { _1.name == w.to_s })
          touched(held(me), [bit(c, k.name)])
        elsif ASKED_ALL.include?(name) || ASKED_ANY.include?(name)
          me = held(me)
          a = row(me)
          scan = "#{a}.ord = cx.rt.ord_scan(#{a}.ord, #{w_dirty(c)}(mut cx, #{me.code})?, #{ks.size}, #{ASKED_ANY.include?(name)})"
          emit "if #{a}.saved && #{a}.ofix == 0 { #{scan} }"
        end
        if LISTED.include?(name) && !%w[as_json to_json].include?(name)
          me = held(me)
          emit "if #{row(me)}.ofix == 1 || #{row(me)}.ofix == 3 { fail cx.rt.elsewhere(#{q("#{name} of a record whose attributes stand in another order")}) }"
        end
      end
      super
    end

    # A required belongs_to (Rails 7.1 and later) is validated where the key is nil or changed: asking whether it
    # changed touches the key, when it is not nil, and then the type of a polymorphic one.
    def test_of_cond(c, cond, me)
      if cond.is_a?(Array) && (r = cond[1])
        a = row(me)
        fk = cols(c).find { _1.name == r.foreign_key.to_s }
        ft = r.polymorphic? && cols(c).find { _1.name == r.foreign_type.to_s }
        if fk.nil? || (r.polymorphic? && !ft) then emit "if #{a}.saved && #{a}.ofix == 0 { #{a}.ofix = 3 }"
        else
          type = ft ? "\nif !#{changed?(me, fk.name).code} && #{a}.c_#{ft.name} is .Some(_) { #{a}.ord = cx.rt.ord_note(#{a}.ord, #{bit(c, ft.name)}) }" : ""
          emit "if #{a}.saved && #{a}.ofix == 0 && #{a}.c_#{fk.name} is .Some(_) { #{a}.ord = cx.rt.ord_note(#{a}.ord, #{bit(c, fk.name)})#{type} }"
        end
      end
      super
    end

    # One attribute of a record as JSON, as Rails' type gives it: an enum's word, nil for a number it has no word for.
    def json_column(c, r, k)
      e = @app.enum(c, k.name)
      return json(V.new("#{r}.c_#{k.name}", [:opt, k.type])) unless e
      emit "match #{r}.c_#{k.name} {"
      nope("the enum #{k.name} of #{c}, kept as text, as JSON") unless e.values.all?(Integer)
      e.each { |w, val| emit ".Some(#{val}) => cx.rt.json(#{text(w)})," }
      emit "_ => cx.rt.lit(\"null\")"
      emit "}"
    end
    # A record as JSON: in the order its attributes stand.
    def json(v)
      return super unless v.is_a?(V) && !v.parts && v.type.is_a?(Array) && v.type[0] == :obj && (@app.model(v.type[1]) rescue nil)
      c = v.type[1]
      ks = cols(c)
      v = hold(v.code, v.type) unless v.code.match?(/\A\w+\z/)
      r = rec(v)
      plain, = lines do
        page "{"
        ks.each_with_index { |k, j| page "#{"," if j.positive?}\"#{k.name}\":"; json_column(c, r, k) }
        page "}"
      end
      i = tmp
      ordered, = lines do
        emit "cx.rt.lit(\"{\")"
        emit "for #{i} in 0..#{ks.size}u64 {"
        emit "if #{i} > 0 { cx.rt.lit(\",\") }"
        emit "match cx.rt.ord_col(#{r}.ord, #{ks.size}, #{i}.to_u8()) {"
        ks.each_with_index do |k, j|
          arm, = lines { page "\"#{k.name}\":"; json_column(c, r, k) }
          emit "#{j} => {"
          @fn.lines.concat(arm)
          emit "}"
        end
        emit "_ => {}"
        emit "}"
        emit "}"
        emit "cx.rt.lit(\"}\")"
      end
      emit "if #{r}.ofix == 3 { fail cx.rt.elsewhere(\"a record whose attributes stand in an order not known here\") }"
      emit "if #{r}.ofix == 1 {"
      @fn.lines.concat(ordered)
      emit "} else {"
      @fn.lines.concat(plain)
      emit "}"
    end
  end
  class Compiler
    prepend Orders
  end
end
