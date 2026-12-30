# URI.parse and what is asked of an address, against Ruby's own URI.
require "uri"
module Lab
  DEFAULT = "https://example.org"
  def self.base(s)
    uri = URI.parse(s.to_s.strip)
    uri.is_a?(URI::HTTP) && uri.host.present? ? uri.to_s.chomp("/") : DEFAULT
  rescue URI::InvalidURIError
    "bad"
  end
  def self.show(s) = (u = URI.parse(s); [u.scheme, u.userinfo, u.host, u.port, u.path, u.query, u.fragment, u.to_s])
  def self.case_0 = base("https://Site.example.com/")
  def self.case_1 = base("http://a.b:8080/x/y?q=1#f")
  def self.case_2 = base("ftp//nope")
  def self.case_3 = base("not a uri")
  def self.case_4 = base("x-other:a@b.c")
  def self.case_5 = base("")
  def self.case_6 = base(nil)
  def self.case_7 = show("HTTP://User:pw@Host.example:80/a%20b?x=1 2&y=<z>#frag")
  def self.case_8 = show("/just/a/path?q")
  def self.case_9 = show("https://[::1]:8443")
  def self.case_10 = show("//host.only")
  def self.case_11 = show("x-custom:opaque?part")
  def self.case_12 = URI.parse("https://a.b/c/d?e=f").request_uri
  def self.case_13 = URI.parse("https://a.b").request_uri
  def self.case_14 = (u = URI("https://a.b/x"); v = u.dup; v.path = "/fr/x"; [u.to_s, v.to_s])
  def self.case_15 = (URI.parse("http://a.b/%zz?%zz") rescue "bad")
  def self.case_16 = (URI.parse("http://a b/") rescue "bad")
  def self.case_17 = [URI.parse("https://a.b").host == "a.b", URI.parse("/p").host.nil?, URI.parse("http://[::1]/").hostname]
  def self.case_18 = (u = URI("http://a.b/x"); u.path = "no-slash"; u.to_s) rescue "bad path"
  def self.case_19 = show("http://a.b:/x")
end
