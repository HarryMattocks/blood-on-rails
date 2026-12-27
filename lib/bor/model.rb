module Bor
  # One ActiveRecord class, described from the live class, and its Blood struct.
  class Model
    TYPES = { integer: ["i64", "int"], string: ["str", "str"], text: ["str", "str"], boolean: ["bool", "bool"],
              decimal: ["bor.Dec", "dec"], datetime: ["bor.Time", "time"] }.freeze
    LIFECYCLE = %i[before_commit commit create destroy find initialize rollback save touch update validate validation].freeze
    KIND = { "int" => :int, "str" => :str, "bool" => :bool, "dec" => :dec, "time" => :time }.freeze

    attr_reader :klass, :columns

    def initialize(klass)
      @klass = klass
      raise Unsupported, "#{klass} has no plain integer id" unless klass.primary_key == "id" && klass.columns_hash["id"].type == :integer
      raise Unsupported, "#{klass} uses single-table inheritance" if klass.columns_hash.key?(klass.inheritance_column) || klass.descends_from_active_record? == false
      busy = %i[find initialize].select { |k| callbacks(k).any? }
      raise Unsupported, "#{klass} has #{busy.join(" and ")} callbacks" if busy.any?
      @columns = klass.columns.map do |c|
        type = klass.type_for_attribute(c.name)
        kind = TYPES[c.type] or raise Unsupported, "#{klass}##{c.name} has column type #{c.type}"
        raise Unsupported, "#{klass}##{c.name} has a custom attribute type" unless type.type == (c.type == :string ? :string : c.type) && !type.class.name.match?(/Enum|Serialized|Encrypted/)
        [c.name, *kind]
      end
    end

    # Callbacks ActiveRecord installs on every model. They only act on normalised or encrypted attributes.
    FRAMEWORK = %i[normalize_changed_in_place_attributes cant_modify_encrypted_attributes_when_frozen].freeze

    def callbacks(name)
      return [] unless klass.respond_to?(:"_#{name}_callbacks")
      klass.public_send(:"_#{name}_callbacks").reject { |c| FRAMEWORK.include?(c.filter) }
    end

    def name = klass.name.gsub("::", "_")
    def struct = "m.#{name}"
    def row = "m.#{name}Row"
    def kind(col) = (c = columns.assoc(col.to_s)) && KIND[c[2]]
    def list = columns.map { |n, _, _| %("#{klass.table_name}"."#{n}") }.join(", ")

    # Does reading or writing this attribute reach ActiveRecord's own generated method?
    def plain?(meth)
      m = klass.instance_method(meth)
      m.owner == klass.send(:generated_attribute_methods) || m.owner.to_s.include?("GeneratedAttributeMethods")
    rescue NameError
      kind(meth.to_s.delete_suffix("=")) ? true : false
    end

    def write_blockers
      out = (LIFECYCLE - %i[find initialize destroy validate]).select { |k| callbacks(k).any? }.map { |k| "#{k} callbacks" }
      own = callbacks(:validate).map(&:filter).reject { |f| f.is_a?(ActiveModel::Validator) }
      out << "custom validation" if own.any?
      out << "counter cache, touch or autosave associations" if klass.reflect_on_all_associations.any? { |a| a.options.slice(:counter_cache, :touch, :autosave).any? }
      out << "optimistic locking" if klass.locking_enabled?
      out << "read-only attributes" if klass.readonly_attributes.any?
      out << "normalised attributes" if klass.normalized_attributes.any?
      out << "encrypted attributes" if klass.encrypted_attributes&.any?
      out
    end

    def destroy_blockers
      out = %i[destroy commit rollback before_commit touch].select { |k| callbacks(k).any? }.map { |k| "#{k} callbacks" }
      out << "optimistic locking" if klass.locking_enabled?
      out
    end

    # [[column, blood condition over `v`, attribute, full message]]
    def validations
      @validations ||= klass.validators.flat_map { |v| validation(v) }
    end

    def validation(v)
      o = v.options
      bad = o.keys - %i[message minimum maximum is only_integer greater_than greater_than_or_equal_to less_than less_than_or_equal_to in within allow_nil allow_blank]
      raise Unsupported, "validation option #{bad.join(", ")}" if bad.any?
      raise Unsupported, "computed validation message" if o[:message].respond_to?(:call)
      v.attributes.flat_map do |attr|
        k = kind(attr) or raise Unsupported, "validation of #{attr}, which is not a column"
        checks(v, attr, k).map { |cond, key, opts| [attr.to_s, guard(cond, o, k), key, message(attr, key, o, opts)] }
      end
    end

    def guard(cond, o, k)
      return "x is .Some(_) && (#{cond})" if o[:allow_nil] && !o[:allow_blank]
      return "!(bor.is_blank(#{text(k)})?) && (#{cond})" if o[:allow_blank]
      cond
    end

    def text(k) = "bor.#{k}_s(x)"

    def message(attr, key, o, opts)
      e = klass.new.errors
      e.add(attr, key, **opts, **o.slice(:message))
      probe = e.first
      raise Unsupported, "validation message mentions the value" if probe.full_message != klass.new.errors.tap { |x| x.add(attr, key, **opts, value: "zz", **o.slice(:message)) }.first.full_message
      probe.full_message
    end

    def checks(v, attr, k)
      o = v.options
      case v
      when ActiveRecord::Validations::PresenceValidator, ActiveModel::Validations::PresenceValidator
        raise Unsupported, "presence of a boolean" if k == :bool
        [[%i[str].include?(k) ? "bor.is_blank(x)?" : "x is .None", :blank, {}]]
      when ActiveModel::Validations::LengthValidator
        raise Unsupported, "length of a #{k}" unless k == :str
        n = "bor.char_len(x)"
        out = []
        out << ["#{n} < #{Integer(o[:minimum])}", :too_short, { count: o[:minimum] }] if o[:minimum]
        # Rails skips a maximum check when the value is nil.
        out << ["#{n} > #{Integer(o[:maximum])}", :too_long, { count: o[:maximum] }] if o[:maximum]
        out << ["#{n} != #{Integer(o[:is])}", :wrong_length, { count: o[:is] }] if o[:is]
        out
      else
        raise Unsupported, "#{v.class.name.demodulize} validation"
      end
    end

    def defaults = @defaults ||= klass.new.attributes

    def literal(col, value)
      return ".None" if value.nil?
      case kind(col)
      when :int then ".Some(#{value})"
      when :bool then ".Some(#{value})"
      when :str then ".Some(#{Bor.str(value)})"
      when :dec then ".Some(bor.Dec { s: #{Bor.str(value.to_s)} })"
      else raise Unsupported, "default for #{col}"
      end
    end

    def source
      n = name
      o = +"@derive(sql.Row, Eq)\npub struct #{n}Row { #{columns.map { |c, t, _| "#{Bor.id(c)}: Option<#{t}>" }.join(", ")} }\n\n"
      o << "/// `row` is the record, `was` its last saved values, `raw` what the user typed.\n"
      o << "pub struct #{n} { row: #{n}Row, was: Option<#{n}Row>, saved: bool, raw: Vec<(str, str)>, errs: Vec<(str, str)> }\n\n"
      o << "pub fn #{n}.blank() -> #{n} { #{n} { row: #{n}Row { #{columns.map { |c, _, _| "#{Bor.id(c)}: #{literal(c, defaults[c])}" }.join(", ")} }, was: .None, saved: false, raw: [], errs: [] } }\n\n"
      o << "pub fn #{n}.of(move row: #{n}Row) -> #{n} { #{n} { row, was: .None, saved: true, raw: [], errs: [] } }\n\n"
      o << "pub fn #{n}.id(r: #{n}) -> i64 { r.row.id ?? 0 }\n\n"
      o << "pub fn #{n}.has_error(r: #{n}, attr: str) -> bool { for (a, _) in r.errs { if a == attr { return true } }\n    false }\n\n"
      columns.each do |c, _, k|
        f = Bor.id(c)
        o << "/// What a form field shows: the user's own text if they just typed it.\n"
        o << "pub fn #{n}.form_#{f}(r: #{n}) -> Option<str> {\n    for (a, t) in r.raw { if a == #{Bor.str(c)} { return .Some(t.clone()) } }\n    bor.#{k}_s(r.row.#{f})\n}\n\n"
        next if k == "time"
        o << "pub fn #{n}.set_#{f}(mut r: #{n}, text: str) fails { bor.Punt } {\n    if r.saved && r.was is .None { r.was = .Some(r.row.clone()) }\n    r.raw.retain { p => p.0 != #{Bor.str(c)} }\n    r.raw.push((#{Bor.str(c)}, text.clone()))\n    r.row.#{f} = bor.cast_#{k}(text)#{"?" unless %w[str bool].include?(k)}\n}\n\n"
      end
      o << writes unless write_error
      o << destroy if destroy_blockers.empty?
      o
    end

    # Why saving stays on Rails, or nil.
    def write_error
      return @write_error if defined?(@write_error)
      validations
      @write_error = write_blockers.first
    rescue Unsupported => e
      @write_error = e.message
    end

    def writes
      n = name
      o = +"pub fn #{n}.valid(mut r: #{n}) -> bool fails { bor.Punt } {\n    r.errs = []\n"
      validations.each { |c, cond, _, msg| o << "    { let x = r.row.#{Bor.id(c)}.clone()\n      if #{cond} { r.errs.push((#{Bor.str(c)}, #{Bor.str(msg)})) } }\n" }
      o << "    r.errs.is_empty()\n}\n\n"
      cols = columns.reject { |c, _, _| c == "id" }
      stamps = klass.record_timestamps ? cols.map(&:first) & %w[created_at created_on updated_at updated_on] : []
      o << "pub fn #{n}.save(mut r: #{n}, mut cx: bor.Cx) -> bool needs { sql.Db, std.sys.Clock } fails { bor.Punt, sql.Error } {\n    if !r.valid()? { return false }\n    let now = bor.now()\n    if !r.saved {\n"
      stamps.each { |c| o << "        if r.row.#{c} is .None { r.row.#{c} = .Some(now.clone()) }\n" }
      vals = cols.map { |c, _, k| "bor.#{k}_val(r.row.#{Bor.id(c)})#{"?" if k == "dec"}" }
      sql = %(INSERT INTO "#{klass.table_name}" (#{cols.map { |c| %("#{c[0]}") }.join(", ")}) VALUES (#{cols.map { "?" }.join(", ")}) RETURNING "id")
      o << "        let vals: Vec<sql.Val> = [#{vals.join(", ")}]\n        let made = sql.returning_one<m.NewId>(#{Bor.str(sql)}, vals)?\n        cx.wrote = true\n        r.row.id = .Some(made.id)\n        r.saved = true\n"
      o << "    } else if r.was is .Some(old) {\n        let sets: Vec<str> = []\n        let vals: Vec<sql.Val> = []\n"
      cols.each do |c, _, k|
        next if stamps.include?(c) && c.start_with?("updated")
        f = Bor.id(c)
        o << "        if r.row.#{f} != old.#{f} { sets.push(#{Bor.str(%("#{c}" = ?))})\n            vals.push(bor.#{k}_val(r.row.#{f})#{"?" if k == "dec"}) }\n"
      end
      o << "        if sets.len() > 0 {\n"
      stamps.select { |c| c.start_with?("updated") }.each { |c| o << "            r.row.#{c} = .Some(now.clone())\n            sets.push(#{Bor.str(%("#{c}" = ?))})\n            vals.push(bor.time_val(r.row.#{c}))\n" }
      o << "            vals.push(sql.Val.Int(r.id()))\n            let _ = sql.exec(\"UPDATE \\\"#{klass.table_name}\\\" SET ${std.text.join(sets, \", \")} WHERE \\\"#{klass.table_name}\\\".\\\"id\\\" = ?\", vals)?\n            cx.wrote = true\n        }\n    }\n"
      o << "    r.was = .None\n    r.raw = []\n    true\n}\n\n"
    end

    def destroy
      "pub fn #{name}.destroy(r: #{name}, mut cx: bor.Cx) needs { sql.Db } fails { sql.Error } {\n    let vals: Vec<sql.Val> = [sql.Val.Int(r.id())]\n    let _ = sql.exec(#{Bor.str(%(DELETE FROM "#{klass.table_name}" WHERE "#{klass.table_name}"."id" = ?))}, vals)?\n    cx.wrote = true\n}\n\n"
    end

    # A persisted record whose every column holds a marker, and the marker => column map.
    def marker(kinds: %i[int str])
      marks = {}
      row = columns.each_with_index.to_h do |(c, _, k), i|
        v = case k
            when "int" then 918_270_000 + (klass.name.sum % 97) * 100 + i
            when "str" then "borcol#{i}x#{klass.name.sum}"
            end
        marks[v] = c if v
        [c, v]
      end
      [klass.instantiate(row), marks]
    end
  end

  KEYWORDS = %w[as break catch const continue defer else enum errdefer extern fail fails false fn for from if impl in is layer let loop match move mut namespace needs priv provide pub recur region requires return service struct test trait true try type view where while linear bundle with].freeze
  def self.id(n) = KEYWORDS.include?(n) ? "r##{n}" : n
  # A Ruby string as a Blood string literal.
  def self.str(s)
    s = s.to_s
    raise Unsupported, "text is not UTF-8" unless s.encoding == Encoding::UTF_8 && s.valid_encoding? || s.ascii_only?
    '"' + s.gsub(/[\\"$\n\r\t]/) { |c| { "\\" => "\\\\", '"' => '\\"', "$" => "$$", "\n" => "\\n", "\r" => "\\r", "\t" => "\\t" }[c] } + '"'
  end
end
