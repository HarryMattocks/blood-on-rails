# Method, UnboundMethod and Proc.

module MethodText__
  # "(a, b=..., *rest, k:, **opts, &block)"
  def self.parameters(list)
    all = list.size == 3 && list[0] == %i[rest *] && list[1] == %i[keyrest **] && list[2] == %i[block &]
    return "(...)" if all

    out = ""
    list.each_with_index do |(kind, name), i|
      out << ", " if i > 0
      case kind
      when :req then out << (name || "_").to_s
      when :opt then out << "#{name || "_"}=..."
      when :keyreq then out << "#{name}:"
      when :key then out << "#{name}: ..."
      when :rest then out << (name == :* ? "*" : "*#{name}")
      when :keyrest
        if name != :** then out << "**#{name}"
        elsif i > 0 then out.slice!(-2, 2)
        else out << "**"
        end
      when :block then out << (name == :& ? "..." : "&#{name || "block"}")
      when :nokey then out << "**nil"
      end
    end
    "(#{out})"
  end

  def self.tail(method)
    text = "#{method.name}"
    text << "(#{method.original_name})" if method.name != method.original_name
    text << parameters(method.parameters)
    where = method.source_location
    text << " #{where.join(":")}" if where
    text
  end
end

class Method
  def inspect
    from = __from
    home = __home
    me = receiver
    if from.singleton_class?
      held = from.attached_object
      if me.equal?(held)
        if home.equal?(from) || Module === me
          return "#<#{self.class}: #{me.inspect}.#{MethodText__.tail(self)}>" if home.singleton_class?
        end
      end
      from = from.superclass while from.singleton_class? && !(Module === from.attached_object)
    end
    if home.singleton_class? && !home.equal?(from)
      return "#<#{self.class}: #{me.inspect}(#{home.attached_object.inspect}).#{MethodText__.tail(self)}>"
    end

    "#<#{self.class}: #{from.inspect}#{"(#{home})" unless home.equal?(from)}##{MethodText__.tail(self)}>"
  end
  alias to_s inspect

  def dup = super
  def clone = super
  def curry(arity = nil) = to_proc.curry(arity)
  def >>(other) = to_proc >> other
  def <<(other) = to_proc << other
end

class UnboundMethod
  def dup = super
  def clone = super
  def inspect = "#<#{self.class}: #{__home.inspect}##{MethodText__.tail(self)}>"
  alias to_s inspect
end

class Proc
  def self.new(*args, **opts, &block)
    raise ArgumentError, "tried to create Proc object without a block" unless block

    made = block.class.equal?(self) ? block : block.__as(self)
    made.__send__(:initialize, *args, **opts) unless equal?(Proc) && args.empty? && opts.empty? && Proc.__as_made?(:initialize)
    made
  end

  # `lambda` says how to see the parameters, as those of a lambda or not.
  def parameters(lambda: nil)
    (from = __of_method) ? from.parameters : __parameters(lambda.nil? ? __lambda? : lambda)
  end

  def self.__callable(other)
    return other if Proc === other || Method === other || other.respond_to?(:call, true)

    raise TypeError, "callable object is expected"
  end

  def >>(other)
    Proc.__callable(other)
    first = self
    made = proc { |*args, **opts, &block| other.call(first.call(*args, **opts, &block)) }
    __lambda? ? made.__as_lambda : made
  end

  def <<(other)
    Proc.__callable(other)
    last = self
    made = proc { |*args, **opts, &block| last.call(other.call(*args, **opts, &block)) }
    !(Proc === other) || other.__lambda? ? made.__as_lambda : made
  end

  def curry(arity = nil)
    least = __arity
    most = least >= 0 ? least : (parameters.any? { |kind, _| kind == :rest } ? nil : parameters.count { |kind, _| kind == :req || kind == :opt })
    least = __lambda? || least >= 0 ? (least < 0 ? -least - 1 : least) : -least - 1
    if arity.nil?
      arity = least
    else
      arity = __int(arity)
      if __lambda? && (arity < least || (most && arity > most))
        want = most.nil? ? "#{least}+" : least == most ? least : "#{least}..#{most}"
        raise ArgumentError, "wrong number of arguments (given #{arity}, expected #{want})"
      end
    end
    __curry([].freeze, arity)
  end

  def __curry(passed, arity)
    whole = self
    made = proc do |*args, &block|
      now = (passed + args).freeze
      if now.size < arity
        __rb_warn("given block not used") if block
        whole.__curry(now, arity)
      else
        whole.call(*now, &block)
      end
    end
    __lambda? ? made.__as_lambda : made
  end

  def inspect
    text = Kernel.instance_method(:to_s).bind_call(self).delete_suffix(">")
    text = text.sub(/\A#<.*(?=:0x\h+\z)/m) { "#<#{self.class}" } unless instance_of?(Proc)
    if (name = __symbol)
      text << "(&#{name.inspect})"
    elsif (where = __source_location)
      text << " #{where.join(":")}"
    end
    text << " (lambda)" if __lambda?
    text << ">"
    text.ascii_only? ? text.force_encoding(Encoding::BINARY) : text
  end
  alias to_s inspect

  def ruby2_keywords
    raise FrozenError.__new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

    case __ruby2_keywords
    when 1 then __rb_warn("Skipping set of ruby2_keywords flag for proc (proc accepts keywords or post arguments or proc does not accept argument splat)")
    when 2 then __rb_warn("Skipping set of ruby2_keywords flag for proc (proc created from method)")
    when 3 then __rb_warn("Skipping set of ruby2_keywords flag for proc (proc not defined in Ruby)")
    end
    self
  end

  def hash = __hash
  def dup = super
  def clone = super
end
