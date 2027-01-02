# The club's seals: drawings kept as files of the app, read and made ready by the app's own Ruby (an XML parser has
# them), and put into a page by a helper. What is made of a file is kept for as long as the process lives.
module SealHelper
  SEALS = Rails.root.join("app/assets/images")
  DRAWN = Concurrent::Map.new
  WORDS = {}

  # The drawing itself, in a tag of the page's choosing; nothing where there is no such seal.
  def seal(name, title: nil, **options)
    drawn = SealHelper.drawn(name.to_s)
    return "".html_safe unless drawn

    given = drawn[:attributes].merge(options.stringify_keys) { |key, was, now| key == "class" ? "#{was} #{now}" : now }
    given["title"] = title if title.present?
    content_tag(:span, drawn[:body].html_safe, given)
  end

  # (Whether the file is there is asked each time, so this is asked each time: a seal that goes is seen.)
  def self.drawn(name)
    raise ArgumentError, "no seal is called #{name.inspect}" unless name.match?(/\A[\w-]+\z/)

    path = SEALS.join("#{name}.svg")
    return nil unless path.file?

    DRAWN.compute_if_absent(name) do
      svg = Nokogiri::XML(path.read).remove_namespaces!.at_xpath("//svg")
      { attributes: { "class" => "seal", "data-box" => svg["viewBox"].to_s }, body: svg.children.to_xml.squish }
    end
  end

  # How many shapes a seal has: a text, kept by the name.
  def self.shapes(name) = WORDS[name] ||= "#{name} has #{Nokogiri::XML(SEALS.join("#{name}.svg").read).remove_namespaces!.xpath("//svg//*").size} shapes"

  # What was given, by its kind: the class named says something of the value only, so this may be asked of the app's
  # own Ruby. Whose seal it is, by who is signed in: that is of this request, and may not.
  def self.kind(given) = given.is_a?(String) ? "a word" : given.is_a?(Time) ? "a time" : given.is_a?(Numeric) ? "a number" : "something else"
  def self.owner(name) = Current.user.is_a?(User) ? "#{name}, a member's" : "#{name}, nobody's"

  # How long its file is: read each time it is asked, so asked each time.
  def self.length(name) = "#{SEALS.join("#{name}.svg").read.bytesize} bytes"
end
