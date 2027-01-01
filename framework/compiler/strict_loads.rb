# frozen_string_literal: true
module Bor
  # Strict loading: an association read that was not loaded beforehand is an error in Rails (StrictLoadingViolationError,
  # unless the app says to log it only). A compiled page reads what it needs, loaded or not, and would answer where
  # Rails does not, so such reads are Rails'. What only loads beforehand, or not (skip_preloading!), changes no answer.
  module StrictLoads
    def typed_call(me, n, args, used)
      t = me.type
      t = t[1] if t.is_a?(Array) && t[0] == :opt
      if t.is_a?(Array) && t[0] == :rel
        if n.name == :strict_loading && !(args.size == 1 && args[0].is_a?(Prism::FalseNode))
          return nope("strict_loading, where a record read through it and not loaded beforehand is an error", n) if strict_raises?
        end
        return me if n.name == :skip_preloading! && args.empty? && !n.block
      elsif t.is_a?(Array) && t[0] == :obj && t[1].is_a?(String) && strict_read?(t[1], n.name)
        return nope("#{n.name} of #{t[1]}, whose records load it strictly: an error in Rails where it was not loaded beforehand", n)
      end
      super
    end

    def strict_raises?
      act = (Rails.application.config.active_record.action_on_strict_loading_violation rescue nil)
      act.nil? || act == :raise
    end
    def strict_read?(c, name)
      return false unless strict_raises?
      k = (@app.model(c) rescue nil) or return false
      return false unless k.is_a?(Class) && k < ActiveRecord::Base
      r = k.reflect_on_association(name) or return false
      k.strict_loading_by_default || r.options[:strict_loading] == true
    end
  end
  class Compiler
    prepend StrictLoads
  end
end
