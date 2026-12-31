# What a hall has: how many seats a row may hold, where that is not fixed.
Hall = Data.define(:name, :sizes, :usual) do
  def seats(asked)
    allowed = sizes or return usual
    return asked.clamp(allowed.min, allowed.max) if asked
    allowed.include?(usual) ? usual : allowed.end
  end
end
Hall::ALL = [ Hall.new(name: "main", sizes: 3..10, usual: 12), Hall.new(name: "small", sizes: -2..4, usual: 2), Hall.new(name: "attic", sizes: nil, usual: 7) ].freeze
def Hall.named(name) = Hall::ALL.find { _1.name == name }
