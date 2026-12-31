# One stamp for each article: when it, its comments and the club's readers last changed, asked of the database in
# one go, as one UNION of queries that are written for their SQL.
class Stamps
  def initialize(articles)
    ids = articles.map(&:id)
    parts = [
      Article.where(id: ids).select("'a' AS kind, id AS a, NULL AS b, updated_at AS at"),
      Comment.where(article_id: ids).group(:article_id).select("'c', article_id, COUNT(*), MAX(updated_at)"),
      Comment.where(article_id: ids).select("'p', article_id, id, updated_at"),
      User.select("'u', 0, NULL, MAX(updated_at)").having("COUNT(*) > 0")
    ]
    rows = ApplicationRecord.connection.select_rows(parts.map { _1.to_sql }.join(" UNION ALL "), "Stamps")
    @stamps = rows.to_h { |kind, a, b, at| [ [ kind, a.to_i, (b.to_i if b && kind == "p") ], "#{at}#{"x#{b}" if kind == "c"}" ] }
  end

  def any?(kind) = @stamps.keys.any? { _1.first == kind }

  # The stamp of one article: a digest of every moment it hangs on.
  def for(article, comment_id) = Digest::MD5.hexdigest(spelt(article, comment_id))

  # What the digest is of: each moment as a number or as the database wrote it.
  def spelt(article, comment_id)
    parts = [ article.updated_at, @stamps[[ "a", article.id, nil ]], @stamps[[ "c", article.id, nil ]], @stamps[[ "p", article.id, comment_id ]], @stamps[[ "u", 0, nil ]] ]
      .map { _1.respond_to?(:to_f) && !_1.is_a?(String) ? _1.to_f : _1.to_s }
    parts.join("|")
  end

  def said(article) = [ @stamps[[ "a", article.id, nil ]], @stamps[[ "c", article.id, nil ]] ].map { _1 || "-" }.join(" | ")
end
