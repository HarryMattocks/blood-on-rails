class String
  # Runs where a built-in that has ended was gone back into (src/cont.blood).
  def __reentered = raise(RuntimeError, self)
end

RubyVM::FrozenCore.built_in["continuation"] = lambda do
  warn("callcc is obsolete; use Fiber instead", uplevel: 0) unless $VERBOSE.nil?
  continuation = Class.__new
  Object.const_set(:Continuation, continuation)
  continuation.class_eval do
    singleton_class.__send__(:undef_method, :new)
    def self.allocate = raise(TypeError, "allocator undefined for #{self}")

    def call(*args)
      raise "continuation called across threads" unless @__thread.equal?(Thread.current)
      raise "continuation called across fiber" unless @__fiber.equal?(Fiber.current)

      Fiber.__leap(@__copy, [args.__size > 1 ? args : args.__at(0)])
    end
    alias_method :[], :call

    def __begin
      @__thread = Thread.current
      @__fiber = Fiber.current
      @__copy = nil
      self
    end

    def __copy=(copy)
      @__copy = copy
    end
  end

  Kernel.module_eval do
    def callcc
      raise LocalJumpError, "no block given" unless block_given?

      made = Continuation.__blank.__begin
      # The copy's number the first time, and what `call` was given in a list after that.
      got = Fiber.__capture(made)
      return got.__at(0) if Array === got

      made.__copy = got
      yield made
    end
    module_function :callcc
  end
end
