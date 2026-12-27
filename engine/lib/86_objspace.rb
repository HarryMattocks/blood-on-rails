# The part of the objspace library that CRuby has in C, which looks into its heap; Ruby's own objspace.rb is on top.
# src/objspace.blood looks into the engine's.
RubyVM::FrozenCore.built_in["objspace.so"] = lambda do
  wrapper = Class.new do
    def initialize(inner)
      @__inner = inner
    end

    def __inner = @__inner
    def type = :T_IMEMO
    def internal_object_id = __id__
    def inspect = "#<InternalObject:0x#{(__id__ * 8).to_s(16).rjust(16, "0")} T_IMEMO>"
    def instance_variables = []
  end
  ObjectSpace.const_set(:InternalObjectWrapper, wrapper)
  wrapper.singleton_class.undef_method(:new, :allocate)

  module ObjectSpace
    class << self
      def __told((values, inner))
        values + inner.map { |one| InternalObjectWrapper.__blank.tap { |made| made.__send__(:initialize, one) } }
      end

      # A hash to count in, with what is in it set to 0.
      def __counting(given)
        raise ArgumentError, "wrong number of arguments (given #{given.size}, expected 0..1)" if given.size > 1
        raise TypeError, "non-hash given" unless given.empty? || Hash === given[0] || given[0].nil?

        into = given[0] || {}
        into.each_key { |key| into[key] = 0 }
        into
      end
    end

    module_function

    def memsize_of(object) = RubyVM::FrozenCore.__memsize(object)

    def memsize_of_all(*of)
      raise ArgumentError, "wrong number of arguments (given #{of.size}, expected 0..1)" if of.size > 1

      ObjectSpace.__all(of[0]).sum { |object| RubyVM::FrozenCore.__memsize(object) }
    end

    def count_objects_size(*into)
      into = ObjectSpace.__counting(into)
      total = 0
      ObjectSpace.__all(nil).each do |object|
        size = RubyVM::FrozenCore.__memsize(object)
        type = ObjectSpace.__type(object)
        into[type] = (into[type] || 0) + size
        total += size
      end
      into[:TOTAL] = total
      into
    end

    def count_symbols(*into)
      into = ObjectSpace.__counting(into)
      count = Symbol.all_symbols.size
      into.update(mortal_dynamic_symbol: 0, immortal_dynamic_symbol: 0, immortal_static_symbol: count, immortal_symbol: count)
    end

    def count_nodes(*into) = ObjectSpace.__counting(into)

    def count_tdata_objects(*into)
      into = ObjectSpace.__counting(into)
      ObjectSpace.__all(nil).each { |object| into[object.class] = (into[object.class] || 0) + 1 if ObjectSpace.__type(object) == :T_DATA }
      into
    end

    def count_imemo_objects(*into)
      into = ObjectSpace.__counting(into)
      into[:imemo_env] = ObjectSpace.count_objects[:T_IMEMO] || 0
      into
    end

    def reachable_objects_from(object)
      refs = InternalObjectWrapper === object ? ObjectSpace.__inner_refs(object.__inner) : ObjectSpace.__refs(object)
      refs && ObjectSpace.__told(refs)
    end

    def reachable_objects_from_root = ObjectSpace.__roots.to_h { |name, refs| [name, ObjectSpace.__told(refs)] }.compare_by_identity

    def internal_class_of(object) = InternalObjectWrapper === object ? nil : Kernel.instance_method(:class).bind_call(object)

    def internal_super_of(object)
      raise ArgumentError, "class or module is expected" unless Module === object

      Class === object ? object.superclass : nil
    end

    def trace_object_allocations
      ObjectSpace.trace_object_allocations_start
      begin
        yield
      ensure
        ObjectSpace.trace_object_allocations_stop
      end
    end

    def trace_object_allocations_start
      count = ObjectSpace.instance_variable_get(:@__tracing) || 0
      ObjectSpace.instance_variable_set(:@__tracing, count + 1)
      ObjectSpace.__births(true) if count == 0
      nil
    end

    def trace_object_allocations_stop
      count = ObjectSpace.instance_variable_get(:@__tracing) || 0
      return if count == 0

      ObjectSpace.instance_variable_set(:@__tracing, count - 1)
      ObjectSpace.__births(false) if count == 1
      nil
    end

    def trace_object_allocations_clear = ObjectSpace.__births_clear
    def trace_object_allocations_debug_start = ObjectSpace.trace_object_allocations_start
    def allocation_sourcefile(object) = ObjectSpace.__birth(object)&.at(0)
    def allocation_sourceline(object) = ObjectSpace.__birth(object)&.at(1)
    def allocation_class_path(object) = ObjectSpace.__birth(object)&.at(2)
    def allocation_method_id(object) = ObjectSpace.__birth(object)&.at(3)
    def allocation_generation(object) = ObjectSpace.__birth(object)&.at(4)

    def _dump(object, output)
      text = case object
             when nil then "null"
             when true, false, Integer
               Integer === object && !ObjectSpace.__immediate?(object) ? ObjectSpace.__dump(object) : object.to_s
             when Float then format("%#g", object)
             when Symbol
               value = ObjectSpace.__dump(object.name)[/"value":("(?:\\.|[^"\\])*")/, 1] || object.name.inspect
               "{\"type\":\"SYMBOL\", \"value\":#{value}}"
             else ObjectSpace.__dump(object)
             end
      ObjectSpace.__send__(:__put, output, text)
    end

    def _dump_all(output, _full, since, shapes)
      ObjectSpace.__send__(:__put, output, ObjectSpace.__dump_heap(since, shapes || nil))
    end

    def _dump_shapes(output, since) = ObjectSpace.__send__(:__put, output, ObjectSpace.__dump_shapes(since || 0))

    def __put(output, text)
      return output << text if String === output

      output.write(text)
      output.flush
    end
  end
end
