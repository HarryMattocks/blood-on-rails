# frozen_string_literal: true
module Bor
  # has_json :settings, voice_notes_enabled: true (Rails 8.2): the reader gives an accessor over the column's JSON, with
  # the schema's defaults where a key is not there. `key?` is whether that value is present?; anything else asked of
  # it is Rails'.
  module SchemaJson
    def schema_json?(t) = t.is_a?(Array) && t[0] == :schema_json
    def blood(t) = schema_json?(t) ? blood(t[3]) : super
    def zero(t) = schema_json?(t) ? zero(t[3]) : super
    def show(t) = schema_json?(t) ? "the #{t[2]} of a #{t[1]}" : super
    def schema_defaults(c, attr)
      k = @app.model(c)
      return nil unless k.respond_to?(:schematized_json_attributes) && k.schematized_json_attributes.include?(attr.to_s)
      t = k.attribute_types[attr.to_s]
      t.instance_variable_defined?(:@defaults) ? t.instance_variable_get(:@defaults) : nil
    end
    def obj_call(me, n, args, used)
      c = me.type[1]
      if args.empty? && !n.block && c.is_a?(String) && (d = schema_defaults(c, n.name)) && @app.find_def(c, n.name).nil?
        v = super
        return v unless v
        v = held(settle(v))
        nope("the JSON of #{c}.#{n.name}, which is #{show(v.type)} here", n) unless v.type == :json || v.type == [:opt, :json]
        return V.new(v.code, [:schema_json, c, n.name.to_s, v.type])
      end
      super
    end
    def typed_call(me, n, args, used)
      return super unless schema_json?(me.type)
      d = schema_defaults(me.type[1], me.type[2]) || {}
      key = n.name.to_s.delete_suffix("?")
      nope("`#{n.name}` of #{show(me.type)}", n) unless n.name.to_s.end_with?("?") && d.key?(key) && args.empty? && !n.block
      doc = opt?(me.type[3]) ? me.code : ".Some(#{me.code})"
      V.new("cx.rt.json_key_present(#{doc}, #{q(key)}, #{d[key].present?})?", :bool)
    end
  end
  class Compiler
    prepend SchemaJson
  end
end
