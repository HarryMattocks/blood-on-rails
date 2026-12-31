# Keeps paragraphs, links and stress in a reader's own words; a heading becomes a paragraph.
class MildScrubber < Rails::HTML::PermitScrubber
  TAGS = %w[p br a strong em].freeze
  RENAME = { "h1" => "p", "h2" => "p", "div" => "p", "b" => "strong", "i" => "em" }.freeze

  def initialize
    super
    self.tags = TAGS
    self.attributes = %w[href title]
  end

  def scrub(node)
    node.name = RENAME[node.name] if node.element? && RENAME.key?(node.name)
    if node.name == "script"
      node.remove
      return STOP
    end
    super
  end

  protected
    def scrub_attributes(node)
      super
      node["rel"] = "nofollow" if node.name == "a" && node["href"].to_s.start_with?("http")
    end
end
