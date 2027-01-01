# A page of articles: a list of its own that keeps the query it came from. What that query names is loaded
# beforehand only when Rails' renderer asks the page for it (preload_associations), for the articles it renders.
class Article::Page < Array
  def self.load(relation, size) = new(relation.skip_preloading!.last(size), relation)

  def initialize(records, relation)
    super(records)
    @relation = relation
  end

  def loaded? = true
  def preload_associations(records) = @relation.preload_associations(records)
  def titles = map(&:title)
end
