# Objects of a program's own classes, constants that hold them, blocks, and what is kept between calls.
module Lab
  class Animal
    attr_reader :name, :legs
    attr_accessor :mood
    attr_writer :secret
    def initialize(name, legs = 4, mood: "calm")
      @name = name
      @legs = legs
      @mood = mood
    end
    def to_s = "#{name} (#{legs})"
    def speak = "..."
    def describe = "#{name} says #{speak}#{loud? ? "!" : ""}"
    def ==(other) = other.is_a?(Animal) && name == other.name
    def secret? = !@secret.nil?
    def self.wild(name) = new(name, 4, mood: "wild")
    private
    def loud? = false
  end
  module Loud
    def loud? = true
    def shout = speak.upcase
  end
  class Dog < Animal
    include Loud
    def speak = "woof"
    def fetch(thing) = "#{name} fetches #{thing}"
  end
  class Bird < Animal
    def initialize(name) = super(name, 2)
    def speak = "tweet"
  end
  Point = Struct.new(:x, :y) do
    def dist2 = x * x + y * y
  end
  Opts = Struct.new(:a, :b, keyword_init: true)
  Coin = Data.define(:value, :unit) do
    def to_s = "#{value}#{unit}"
    def more?(other) = value > other.value
  end
  PENNY = Coin.new(value: 1, unit: "p")
  POUND = Coin.new(100, "p")
  COINS = [PENNY, Coin.new(value: 5, unit: "p"), POUND].freeze
  BY_NAME = { "penny" => PENNY, "pound" => POUND }.freeze
  REX = Dog.new("Rex")
  DOUBLE = ->(n) { n * 2 }
  PICK = { small: ->(c) { c.value < 10 }, big: ->(c) { c.value >= 10 } }.freeze
  LIMIT = 3

  def self.settings = @settings ||= { depth: LIMIT, names: COINS.map(&:to_s) }
  def self.depth = settings[:depth]

  def self.case_0 = Animal.new("Cat").to_s
  def self.case_1 = Animal.new("Ant", 6).legs
  def self.case_2 = Animal.new("Cat", mood: "cross").mood
  def self.case_3 = Dog.new("Rex").describe
  def self.case_4 = Bird.new("Tit").describe
  def self.case_5 = Bird.new("Tit").legs
  def self.case_6 = Dog.new("Rex").shout
  def self.case_7 = Dog.new("Rex").fetch("stick")
  def self.case_8 = Animal.wild("Fox").mood
  def self.case_9 = (a = Animal.new("Cat"); a.mood = "sleepy"; a.mood)
  def self.case_10 = Animal.new("Cat") == Animal.new("Cat")
  def self.case_11 = Animal.new("Cat") == Animal.new("Dog")
  def self.case_12 = Animal.new("Cat") != Dog.new("Cat")
  def self.case_13 = (a = Animal.new("Cat"); a.secret = 3; a.secret?)
  def self.case_14 = Animal.new("Cat").secret?
  def self.case_15 = Dog.new("Rex").is_a?(Animal)
  def self.case_16 = Dog.new("Rex").is_a?(Loud)
  def self.case_17 = Animal.new("x").is_a?(Dog)
  def self.case_18 = Dog.new("Rex").respond_to?(:fetch)
  def self.case_19 = Animal.new("x").respond_to?(:fetch)
  def self.case_20 = Animal.new("x").respond_to?(:loud?)
  def self.case_21 = Point.new(3, 4).dist2
  def self.case_22 = (p = Point.new(1, 2); p.x = 10; p.x + p.y)
  def self.case_23 = Point.new(1, 2) == Point.new(1, 2)
  def self.case_24 = Point.new(1, 2) == Point.new(1, 3)
  def self.case_25 = Point.new(1).y
  def self.case_26 = Opts.new(a: 1, b: "two").b
  def self.case_27 = Coin.new(value: 2, unit: "p").to_s
  def self.case_28 = PENNY.to_s
  def self.case_29 = COINS.map(&:to_s).join(" ")
  def self.case_30 = COINS.sum(&:value)
  def self.case_31 = BY_NAME["pound"].value
  def self.case_32 = BY_NAME["shilling"]&.value
  def self.case_33 = PENNY == Coin.new(value: 1, unit: "p")
  def self.case_34 = PENNY.with(value: 2).to_s
  def self.case_35 = PENNY.with(value: 2) == PENNY
  def self.case_36 = POUND.more?(PENNY)
  def self.case_37 = PENNY.to_h[:unit]
  def self.case_38 = COINS.find { _1.value == 5 }.to_s
  def self.case_39 = COINS.include?(Coin.new(value: 5, unit: "p"))
  def self.case_40 = COINS.index(POUND)
  def self.case_41 = REX.describe
  def self.case_42 = DOUBLE.call(21)
  def self.case_43 = DOUBLE.(4) + DOUBLE[5]
  def self.case_44 = COINS.select(&PICK[:small]).size
  def self.case_45 = COINS.count { |c| PICK[:big].call(c) }
  def self.case_46 = depth
  def self.case_47 = settings[:names].join(",")
  def self.case_48 = (a = Animal.new("Cat"); b = a; b.mood = "shared"; a.mood)
  def self.case_49 = COINS.first.frozen?
  def self.case_50 = (x = Dog.new("Rex"); y = x.dup; y.mood = "other"; "#{x.mood}/#{y.mood}")
  def self.case_51 = [Dog.new("a"), Bird.new("b")].map(&:speak).join("/")
  def self.case_52 = [Dog.new("a"), Bird.new("b"), Animal.new("c")].map { |a| a.describe }.join("|")
  def self.case_53 = (pet = LIMIT > 2 ? Dog.new("d") : Bird.new("b"); pet.speak)
  def self.case_54 = [Dog.new("a"), Bird.new("b")].count { _1.is_a?(Loud) }
  def self.case_55 = Animal.new("x").then { |a| a.name * 2 }
  def self.case_56 = Animal.new("x").tap { |a| a.mood = "tapped" }.mood
  def self.case_57 = Coin.members.join(",")
  def self.case_58 = Animal.new("x").frozen?
  def self.case_59 = (a = Animal.new("x"); a.freeze; a.mood = "no"; a.mood)
  def self.case_60 = (PENNY.instance_variable_get(:@value))
  def self.case_61 = Coin.new(value: 1, unit: "p").eql?(PENNY)
  def self.case_62 = PENNY.equal?(COINS.first)
  def self.case_63 = PENNY.equal?(Coin.new(value: 1, unit: "p"))
  def self.case_64 = Dog.new("Rex").class == Dog
  def self.case_65 = Dog.name
  def self.case_66 = (Point.new(5, 6).to_h)[:y]
  def self.case_67 = Animal.new("n").public_send(:describe)
  def self.case_68 = Dog.new("Rex").public_send(:fetch, "ball")
  def self.case_69 = Dog === Dog.new("Rex")
end
