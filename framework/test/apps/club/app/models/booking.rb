# A booking of the hall: what it was asked with is held by an order, which may hold a span of hours, or none, and a rate
# that is worked out when it is asked for.
class Booking
  Order = Data.define(:hall, :span, :rate) do
    def initialize(hall:, span: nil, rate: nil) = super
  end

  def initialize(order) = @order = order

  def told = "#{hall} #{span ? "#{span.first}-#{span.last} (#{span.size}) #{span.cover?(12)}" : "no hours"} #{rate ? rate.call : "no rate"}"
  def same?(other) = span == other.span
  def span = @order.span

  private
    delegate :hall, :rate, to: :@order, private: true
end
