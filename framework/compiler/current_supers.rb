module Bor
  # An attribute of a class of CurrentAttributes that the app writes a method of its own for (def session=(value);
  # super(value); ... end): its `super` is the attribute as Rails keeps it, set or read for the request.
  module CurrentSupers
    def up(n, args, block, keys = nil)
      k = @fn.mod
      d = @fn.def_node
      return super unless @fn.kind == :current && k.is_a?(Class) && k < ActiveSupport::CurrentAttributes && d.respond_to?(:name)
      a = d.name.to_s.chomp("=").to_sym
      return super unless k.respond_to?(:defaults) && k.defaults.key?(a) || current_attr?(k, a)
      nope("super with a block in #{d.name}", n) if block
      vals, named = arguments(args)
      nope("super with names in #{d.name}", n) if named.any? || keys
      if d.name.end_with?("=")
        # `super` alone hands on what the method was given.
        given = n.is_a?(Prism::ForwardingSuperNode) ? [d.parameters&.requireds&.first&.then { @fn.vars[_1.name] }].compact : vals
        nope("super of #{d.name} with #{given.size} things", n) unless given.size == 1
        return current_set(k, a, given[0], n)
      end
      nope("super of #{d.name} with things given", n) unless vals.empty?
      current_get(k, a, n)
    end
    # What `attribute :session, :user` declared: Rails makes a reader and a writer of each in a module of the class's own.
    def current_attr?(k, a)
      m = k.instance_method(a) rescue nil
      w = k.instance_method(:"#{a}=") rescue nil
      [m, w].compact.any? { |x| x.owner.is_a?(Module) && !x.owner.equal?(k) && x.source_location&.first.to_s.end_with?("current_attributes.rb") }
    end
  end
  class Compiler
    prepend CurrentSupers
  end
end
