module TonguesHelper
  def tongue_mark = "#{I18n.locale}!"
  def tongue_title = t("tongues.title").upcase
end
