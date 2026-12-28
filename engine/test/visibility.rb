# private and the like without names: in a method's own code they do nothing much, and a warning says so; in an eval, a block or a
# class body they are what they seem.
$VERBOSE = false
def Warning.warn(text, **) = print(text.sub(/\A.*?:(\d+: )/, '\1'))
class A
  def self.evaluated; module_eval("private; def x; end"); end
  def self.own; private; end
  def self.block; [1].each { private }; end
  def self.instance; instance_eval { private }; end
  def self.klass; class_eval { private; def y; end }; end
  evaluated; own; block; instance; klass
  p private_instance_methods(false).sort
  begin; private; end
  eval "private"
end
module M; def self.f; module_function; end; f; end
