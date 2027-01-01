# Formats of the club's own for times: one as code, one as a text.
Time::DATE_FORMATS[:club_stamp] = ->(time) { (time.to_f * 1000).to_i }
Time::DATE_FORMATS[:club_day] = "%A %-d %B"
