module ArticlesHelper
  STATUS_COLOURS = { "draft" => "grey", "published" => "green", "archived" => "brown" }.freeze

  def status_badge(article)
    tag.span(article.status.humanize, class: "badge", style: "color: #{STATUS_COLOURS[article.status]}")
  end

  def page_links(page, pages)
    return if pages < 2
    safe_join((1..pages).map { |n| n == page ? tag.strong(n) : link_to(n, articles_path(page: n)) }, " ")
  end
end
