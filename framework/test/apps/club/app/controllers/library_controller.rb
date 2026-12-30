# The library desk: one address for each thing plain Ruby is asked to do.
class LibraryController < ApplicationController
  allow_unauthenticated_access
  around_action :at_the_desk
  layout "library"

  def show
    @lines = []
    case params[:what].to_s
    when "book"
      book = Shelf.find(params[:slug])
      @lines << book.to_s << "long: #{book.long?}" << book.tags.join("/")
    when "list" then Shelf.sorted(params[:by].to_s).each_with_index { |b, i| @lines << "#{i + 1}. #{b}" }
    when "tag"
      found = Shelf.tagged(params[:tag].to_s)
      @lines << "#{found.size} found"
      @lines.concat(found.map(&:title))
    when "loan" then loan
    when "shelves" then Shelf.shelves.each { |k, slugs| @lines << "#{k}: #{slugs.join(", ")}" }
    when "long" then Shelf.each_long { |b| @lines << b.slug }
    when "hours" then @lines << Shelf.hours << "#{Shelf::COUNT.call(Shelf::ALL)} books"
    when "words" then words(params[:text].to_s)
    when "site"
      uri = URI.parse(params[:url].to_s)
      @lines << (uri.is_a?(URI::HTTP) ? "the web" : "elsewhere") << "host #{uri.host}" << "path #{uri.path}" << "query #{uri.query}" << uri.to_s
    when "ago"
      from, to = params[:from].to_i, params[:to].to_i
      @lines << helpers.distance_of_time_in_words(from, to) << helpers.distance_of_time_in_words(from, to, include_seconds: true) << helpers.distance_of_time_in_words(Shelf::OPENED + from, Shelf::MOVED)
      @lines << "opened #{helpers.time_ago_in_words(Shelf::OPENED)} ago"
    when "seen" then seen(params[:tags].to_s.split(","))
    when "pill" then return render(html: helpers.dotted(helpers.pill(params[:text].to_s, strong: params[:strong].present?), helpers.number_with_delimiter(Shelf::ALL.sum(&:pages)), "<raw>"))
    when "bare" then return render(html: "<i>#{params[:text]}</i> & co", status: :accepted)
    else raise Shelf::Missing, "no such desk"
    end
    render plain: @lines.join("\n")
  rescue Shelf::Missing => e
    render plain: "missing: #{e.message}", status: :not_found
  rescue URI::InvalidURIError
    render plain: "not an address", status: :unprocessable_entity
  end

  # A page that reads a helper's constant and the library's objects.
  def colours
  end

  # A page that asks Action View for more than tags (app/helpers/library_helper.rb).
  def desk
  end

  # A page that knows its own address, with texts whose values depend on which text it is (GuideHelper).
  def guide
  end

  def topic = render(:guide)

  private
    def at_the_desk
      @desk = "open"
      yield
      response.headers["X-Desk"] = "#{@desk}, #{@lines&.size || 0} lines"
    end

    def loan
      days = params[:days].to_s[/\A\d+\z/]&.to_i || 14
      loan = Shelf::Loan.new(Shelf.find(params[:slug]), days:)
      loan.note = params[:note].presence
      usual = loan == Shelf::Loan.new(Shelf.find("dune"))
      @lines << "fee #{loan.fee}" << (loan.note || "no note") << (usual ? "the usual" : "another")
      @desk = "busy" if loan.fee > 20
    end

    # Which tags are asked for the first time, and which books carry any of them: sets, in the order things went in.
    def seen(tags)
      asked = Set.new
      twice = tags.reject { |t| asked.add?(t) }
      known = Shelf::ALL.flat_map(&:tags).to_set
      carried = Shelf::ALL.select { |b| b.tags.to_set.intersect?(asked) }.map(&:slug)
      @lines << "asked #{asked.to_a.join(",")}" << "twice #{twice.join(",")}" << "known #{(asked & known).size} of #{asked.size}" << "unknown #{(asked - known).to_a.join(",")}"
      @lines << "in words: #{asked.to_a.to_sentence}; #{tags.first(2).to_sentence(two_words_connector: " or ")}" << "share #{(asked.size / 16.0).round(4)} of #{format("%s and %s", *GuideHelper::KEPT)}"
      @lines << tags.map { |t| t.unicode_normalize(:nfkc).match?(/\p{L}{2}/) ? "word" : "not" }.join(",")
      @lines << "carried by #{carried.join(",")}" << "all known: #{asked.subset?(known)}" << "#{(asked | Shelf::QUIET).size} with the quiet ones" << "quiet: #{Shelf::QUIET.include?(tags.first.to_s)}"
    end

    def words(text)
      counts = text.scan(/[a-z]+/).tally.sort_by { |word, n| [ -n, word ] }
      @lines << counts.first(3).map { |word, n| "#{word}=#{n}" }.join(" ")
      @lines << text.gsub(/\d+/) { |d| (d.to_i * 2).to_s }
      @lines << (text =~ /(\w+)@(\w+)/ ? "#{$2} at #{$1}" : "no address")
      first, *rest = text.split(" ")
      @lines << "#{first || "nothing"} and #{rest.size} more"
    end
end
