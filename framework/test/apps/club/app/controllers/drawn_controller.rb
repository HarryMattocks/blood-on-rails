# The same few words, drawn in each way a controller can ask for.
class DrawnController < ApplicationController
  allow_unauthenticated_access
  PARTS = %w[short tall wide].freeze
  SHAPES = [ "%{who} has %{count}", "100%% of %{who}", "nothing asked" ].freeze

  def show
    @title = params[:title].presence || "Drawn"
    case params[:how]
    when "with" then render "drawn/with", locals: { who: params[:who].to_s, article: Article.order(:id).first, loud: true }
    when "bare" then render :with, layout: false, locals: { who: "bare", article: nil, loud: false }
    when "part" then render partial: "drawn/part", locals: { word: params[:who].to_s }
    when "partial_status" then render partial: "part", locals: { word: "gone" }, status: :gone
    when "text" then render "drawn/plain", formats: :text, layout: false
    when "words" then words
    when "card" then @article = Article.order(:id).offset(params[:at].to_i).first
      render :card
    else render :show, status: :accepted
    end
  end

  private def words
    text, most = params[:text].to_s, (params[:most] || 12).to_i
    lines = [ text.truncate(most, separator: " ", omission: "…"), text.truncate(most, omission: ""), text.truncate(most, separator: "an") ]
    shape = params[:shape].presence || SHAPES[most % 3]
    lines << format(shape, who: text, count: most)
    lines << Article.order(:id).first.stamps.join("+")
    lines << PARTS.select { |part| fits?(part) }.join("+")
    lines << PARTS.reject { |part| fits?(part) }.join("+")
    render plain: lines.join("\n")
  end
  def fits?(part) = params[:"is_#{part}"].present?
end
