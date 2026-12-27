require "nokogiri"
def try(name) = puts("#{name}: #{yield.inspect}")
rescue_all = ->(name, &b) { begin; try(name, &b); rescue Exception => e; puts "#{name}: #{e.class}: #{e.message.lines.first}"; end }
define_method(:t) { |name, &b| rescue_all.(name, &b) }
xml = Nokogiri::XML(<<~X)
  <?xml version="1.0"?><!-- top --><r xmlns:a="urn:a" id="1"><a:b k="v">text &amp; more</a:b><c><![CDATA[raw <x>]]></c><d/><é>ü</é></r>
X
t("root") { [xml.root.name, xml.root["id"], xml.root.children.size, xml.encoding, xml.version] }
t("xpath") { xml.xpath("//a:b", "a" => "urn:a").map { |n| [n.text, n["k"], n.namespace.href] } }
t("xpath fn") { [xml.xpath("count(//*)"), xml.xpath("string(//c)"), xml.xpath("1 = 1")] }
t("css") { xml.css("r > c").text }
t("bad xpath") { xml.xpath("//[") }
t("to_xml") { xml.to_xml }
t("canon") { xml.canonicalize }
t("edit") { n = xml.at("d"); n["z"] = "9"; n << "in" << xml.create_element("e", "E", x: 1); n.add_next_sibling("<f/>"); n.to_xml }
t("remove") { xml.at("c").remove; xml.root.element_children.map(&:name) }
t("attrs") { xml.root.attribute_nodes.map(&:to_s) }
t("traverse") { o = []; xml.traverse { |n| o << n.name }; o }
t("dup") { d = xml.dup; d.root["id"] = "2"; [d.root["id"], xml.root["id"]] }
t("errors") { Nokogiri::XML("<a><b></a>").errors.map(&:message) }
t("strict") { Nokogiri::XML("<a><b></a>") { |c| c.strict } }
h = Nokogiri::HTML4("<p class=x>Hi <b>there</b><br>&copy; <a href='/q?a=1&b=2'>é</a><script>if (a < b) {}</script>")
t("html") { h.to_html }
t("html css") { h.css("p.x b, a[href]").map { |n| [n.name, n.text, n["href"]] } }
t("fragment") { Nokogiri::HTML4.fragment("<li>1<li>2").to_html }
t("html5") { Nokogiri::HTML5("<!doctype html><title>T</title><table><tr><td>x</table><p>a<p>b").to_html }
t("html5 errors") { Nokogiri::HTML5("<div><p></div></b>", max_errors: 5).errors.map(&:to_s) }
t("html5 frag") { Nokogiri::HTML5.fragment("<svg viewBox='0 0 1 1'><path d='M0'/></svg><b>x").to_html }
class Doc < Nokogiri::XML::SAX::Document
  attr_reader :log
  def initialize = @log = []
  def start_document = @log << :start
  def end_document = @log << :end
  def start_element(n, a = []) = @log << [n, a]
  def end_element(n) = @log << "/#{n}"
  def characters(s) = @log << s
  def comment(s) = @log << [:c, s]
  def cdata_block(s) = @log << [:cd, s]
  def error(s) = @log << [:err, s]
end
t("sax") { d = Doc.new; Nokogiri::XML::SAX::Parser.new(d).parse("<a x='1'><!--c--><b>t</b><![CDATA[q]]></a>"); d.log }
t("sax error") { d = Doc.new; Nokogiri::XML::SAX::Parser.new(d).parse("<a><b></a>"); d.log }
t("sax raise") { d = Doc.new; def d.start_element(*) = raise("stop"); Nokogiri::XML::SAX::Parser.new(d).parse("<a/>") }
t("push") { d = Doc.new; q = Nokogiri::XML::SAX::PushParser.new(d); q << "<a><b"; q << ">1</b></a>"; q.finish; d.log }
t("html sax") { d = Doc.new; Nokogiri::HTML4::SAX::Parser.new(d).parse("<p>a<b>c</p>"); d.log }
t("reader") { Nokogiri::XML::Reader("<a x='1'><b>t</b></a>").map { |n| [n.name, n.node_type, n.depth, n.value] } }
xsl = Nokogiri::XSLT(<<~X)
  <xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform"><xsl:param name="p"/>
  <xsl:template match="/"><out p="{$p}"><xsl:for-each select="//i"><xsl:sort select="." data-type="number"/><n><xsl:value-of select=". * 2"/></n></xsl:for-each></out></xsl:template></xsl:stylesheet>
X
t("xslt") { xsl.transform(Nokogiri::XML("<l><i>3</i><i>1</i></l>"), ["p", "'v'"]).to_xml }
t("bad xslt") { Nokogiri::XSLT("<x/>") }
t("builder") { Nokogiri::XML::Builder.new { |x| x.root("a" => 1) { x.item "t"; x.cdata "c<" ; x.comment "m" } }.to_xml }
t("schema") { s = Nokogiri::XML::Schema('<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema"><xs:element name="n" type="xs:int"/></xs:schema>'); [s.validate(Nokogiri::XML("<n>1</n>")), s.validate(Nokogiri::XML("<n>x</n>")).map(&:message)] }
t("handler") { xml.xpath("//*[odd(string(@id))]", Class.new { def odd(s) = s.to_i.odd? }.new).map(&:name) }
t("many") { 300.times.sum { |i| Nokogiri::XML("<a><b>#{i}</b></a>").at("b").text.to_i } }
GC.start
t("still") { xml.root.to_xml.size }
