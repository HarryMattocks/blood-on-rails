# A picture in several widths, as a page asks for one: the narrowest that is wide enough.
class Poster
  LADDER = { "small" => 320, "middle" => 480, "large" => 640, "whole" => 1280 }.freeze
  def initialize(url) = @url = url
  def stills
    full, others = @url, {}
    case @url.to_s.include?("none") ? "none" : "ladder"
    when "ladder"
      full = self.class.webp(@url) || @url
      others = ladder
    end
    return others.sort_by(&:last).to_h if others.key?(full)
    { full => 1280 }.merge(others.except(nil)).sort_by(&:last).to_h
  end
  def for(width) = stills.find { |_url, w| w >= width * 0.9 }&.first || @url
  def self.webp(url, name: nil)
    id, still, query = url.to_s.match(%r{/vi/(\w+)/(\w+)\.jpg(\?.*)?\z})&.captures
    "/webp/#{id}/#{name || still}.webp#{query}" if id
  end

  private
    def ladder
      _, still, = @url.to_s.match(%r{/vi/(\w+)/(\w+)\.jpg})&.captures
      top = LADDER[still]
      return {} unless top
      LADDER.each_with_object({}) do |(name, width), out|
        next if width > top
        out[self.class.webp(@url, name:)] = width
      end
    end
end
