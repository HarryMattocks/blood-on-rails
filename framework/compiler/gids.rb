# frozen_string_literal: true
# Global ids: record.to_gid (to_global_id) and what is asked of it: the address "gid://app/Model/id", its parts, and
# the address as a parameter. A record not yet saved has none (Rails raises), and one of a model with several kinds,
# or with a key of its own, is Rails' to name. Signed global ids (to_sgid) are Rails'.
module Bor
  module Gids
    def show(t) = t.is_a?(Array) && t[0] == :gid ? "a global id" : super
    def blood(t) = t.is_a?(Array) && t[0] == :gid ? "u32" : super
    def gid_head(c, n)
      m = @app.model(c)
      nope("the global id of a #{c}, which is one of several kinds or has a key of its own", n) unless defined?(GlobalID) && GlobalID.app && m.descendants.empty? && m.base_class == m && signed_by_id?(m)
      "gid://#{GlobalID.app}/#{m.name}/"
    end
    def gid_id(v) = hold("(#{rec(V.new(v.code, [:obj, v.type[1]]))}.c_id ?? fail cx.rt.elsewhere(\"the global id of a record not yet saved\"))", :int)
    # The pieces of the address, for whoever puts the text together: built on its own inside a text that is still
    # being written it would be written twice.
    def gid_text(v, n) = V.new(nil, :str, nil, [gid_head(v.type[1], n), gid_id(v)])
    # Asked before the method's own source is looked for: the gem's is not what is compiled.
    def typed_call(me, n, args, used)
      return super unless %i[to_gid to_global_id].include?(n.name)
      # A local first written under a condition may be nothing: asked of nothing, this is Ruby's NoMethodError.
      me = need(me, n.name) if opt?(me.type) && me.type[1].is_a?(Array) && me.type[1][0] == :obj
      c = me.type.is_a?(Array) && me.type[0] == :obj ? me.type[1] : nil
      return super unless c.is_a?(String) && args.empty? && n.block.nil? && ((d = @app.find_def(c, n.name)).nil? || d == :none || d.file.to_s.start_with?("/"))
      me = held(me)
      g = V.new(me.code, [:gid, c])
      gid_head(c, n)
      gid_id(g)
      g
    end
    def gid_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil?
      c = me.type[1]
      case n.name
      when :to_s then gid_text(me, n)
      when :to_param then hold("cx.rt.gid_word(#{settle(gid_text(me, n)).code})", :str)
      when :uri, :itself then me
      when :model_id then V.new(nil, :str, nil, [gid_id(me)])
      when :model_name then V.new(text(@app.model(c).name), :str)
      when :app then V.new(text(GlobalID.app.to_s), :str)
      end
    end
    def to_text(v, *more) = v.type.is_a?(Array) && v.type[0] == :gid ? gid_text(v, nil) : super
  end
  class Compiler
    prepend Gids
  end
end
