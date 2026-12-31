# What a module keeps for itself between requests: the titles of articles it was asked for, by id.
module Titles
  def self.of(id)
    @titles ||= {}
    @titles[id] ||= Article.where(id: id).pick(:title).to_s
  end

  def self.known = (@titles || {}).keys.sort.join(",")
end
