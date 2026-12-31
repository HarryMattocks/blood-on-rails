# The club's own rules, set once, some of them as code.
module HouseRules
  class Rules
    attr_accessor :limit, :greeting, :names
    attr_writer :open

    def initialize
      @limit = 3
      @open = true
      @names = {}
    end

    def open? = @open.respond_to?(:call) ? @open.call == true : @open == true
    def named(key) = names.respond_to?(:call) ? names.call[key] : names[key]
  end

  module_function

  def configure = yield(config)
  def config = @config ||= Rules.new
  def open? = config.open?
  def greet(name) = config.greeting.call(name)
end
