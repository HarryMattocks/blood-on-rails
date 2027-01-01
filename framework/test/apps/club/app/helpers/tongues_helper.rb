module TonguesHelper
  def tongue_mark = "#{I18n.locale}!"
  def tongue_title = t("tongues.title").upcase

  # How long ago, in whole minutes, hours or days.
  def tongue_age(seconds)
    if seconds < 1.minute then t("tongues.here")
    elsif seconds < 1.hour then "#{seconds / 1.minute} min"
    elsif seconds < 1.day then "#{seconds / 1.hour} h"
    else "#{seconds / 1.day} d"
    end
  end
end
