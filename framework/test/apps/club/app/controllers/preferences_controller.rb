class PreferencesController < ApplicationController
  allow_unauthenticated_access

  def show
    @theme = cookies[:theme].presence || "light"
    @seen = cookies.signed[:seen]
  end

  def update
    cookies[:theme] = { value: params[:theme].to_s, expires: 30.days, httponly: true }
    cookies.permanent[:font] = "serif & sans"
    cookies.signed[:seen] = { value: "yes \"#{params[:theme]}\" <é>", expires: 1.hour, same_site: :strict }
    cookies.signed.permanent[:count] = 3
    @theme = cookies[:theme]
    redirect_to preferences_path, notice: "Now #{@theme}."
  end

  def destroy
    cookies.delete(:theme)
    cookies.delete(:never_set)
    cookies.delete(:seen, same_site: :strict)
    redirect_to preferences_path, notice: "Forgotten."
  end
end
