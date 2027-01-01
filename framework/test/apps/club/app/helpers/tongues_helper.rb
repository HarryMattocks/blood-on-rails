module TonguesHelper
  def tongue_mark = "#{I18n.locale}!"
  def tongue_title = t("tongues.title").upcase

  # The times in a text made buttons: what was matched is handed whole to another method.
  STAMP = /(?:(\d{1,2}):)?(\d{1,2}):(\d\d)/
  def tongue_stamps(text) = ERB::Util.html_escape(text.to_s).to_str.gsub(STAMP) { tongue_stamp(Regexp.last_match, 2) }.html_safe

  def tongue_stamp(match, more = 0)
    seconds = match[1].to_i * 3600 + match[2].to_i * 60 + match[3].to_i
    tag.button(match[0], type: "button", data: { seconds: seconds + more.to_i })
  end

  # A control whose looks are handed in; more of its own is added to what came, and what came under aria is kept.
  def tongue_control(word, label: false, **options)
    options.merge!(title: word, aria: { label: word }) unless label
    tag.button(word, **options, aria: { **options.fetch(:aria, {}), pressed: label.to_s })
  end

  # A button in a form of its own; the form says more of itself when the word is the page's own.
  def tongue_press(word, own:, **options)
    look = { data: { club_mark: "own" }, class: "own-form" } if own
    button_to word, "/tongues", form: look, **options
  end

  # How long ago, in whole minutes, hours or days.
  def tongue_age(seconds)
    if seconds < 1.minute then t("tongues.here")
    elsif seconds < 1.hour then "#{seconds / 1.minute} min"
    elsif seconds < 1.day then "#{seconds / 1.hour} h"
    else "#{seconds / 1.day} d"
    end
  end
end
