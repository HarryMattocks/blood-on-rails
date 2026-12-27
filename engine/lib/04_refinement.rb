# Refinements. What is in force where lives in the engine (src/refine.blood).

class Refinement < Module
  def import_methods(*modules)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1+)" if modules.empty?

    modules.each do |m|
      raise TypeError, "wrong argument type #{m.class} (expected Module)" unless Module === m && !(Class === m)
      next if m.ancestors.size == 1

      __rb_warn("#{m} has ancestors, but Refinement#import_methods doesn't import their methods")
    end
    modules.each { |m| __import(m) }
    self
  end
  private :import_methods

  def refined_class
    __deprecated("Refinement#refined_class is deprecated and will be removed in Ruby 3.4; use Refinement#target instead")
    target
  end

  def include(*) = raise(TypeError, "Refinement#include has been removed")
  def prepend(*) = raise(TypeError, "Refinement#prepend has been removed")
  private :include, :prepend

  undef_method :append_features, :prepend_features, :extend_object
end

class Module
  def self.used_modules = __in_force.map { |_, _, home| home }.uniq
  def self.used_refinements = __in_force.map { |_, refinement, _| refinement }

  private

  def refine(target, &block)
    raise ArgumentError, "no block given" unless block
    raise ArgumentError, "can't pass a Proc as a block to Module#refine" unless block.__written_here?
    raise TypeError, "wrong argument type #{target.class} (expected Class or Module)" unless Module === target

    __refine(target, &block)
  end

  def using(mod, &block)
    case __use_place(self)
    when 1 then raise RuntimeError, "Module#using is not permitted in methods"
    when 2 then raise RuntimeError, "Module#using is not called on self"
    end
    Module.__check_refining(mod)
    __rb_warn("Module#using doesn't call the given block#{", maybe for Module.new" unless mod.name}.") if block
    __use(mod)
    self
  end

  def self.__check_refining(mod)
    raise TypeError, "wrong argument type #{mod.class} (expected Module)" unless Module === mod && !(Class === mod)
  end
end

class Class
  undef_method :refine
end
