# Says what an address was taken apart into.
class PrintsController < ApplicationController
  allow_unauthenticated_access

  def show
    said = %i[kind page token part ext major minor id].filter_map { |k| "#{k}=#{params[k]}" if params[k] }
    links = [ print_page_path(kind: "news", page: 3), print_list_path(token: "a-b"), print_sheet_path(7), print_sheet_path(7, format: :json) ]
    render plain: [ *said, request.format.json? ? "json" : "other", params[:format].to_s, *links ].join(" ")
  end
end
