# frozen_string_literal: true
module Bor
  # Sessions kept in the database by activerecord-session_store, as the gem ships: its own store, its own record class
  # over a table with `session_id` and `data`, the data Base64 of Marshal. The compiled server reads such a
  # session (runtime/web.blood, kept_session) and never writes one: whatever Rack would write but the cookie's new end
  # (a new session, a changed one, a flash) is handed to Rails.
  module SessionRows
    NAME = "ActionDispatch::Session::ActiveRecordStore"
    # "name|seconds|table|how the cookie ends", or nil where the store is another or set up in a way of its own.
    def self.shape
      m = Rails.application.middleware.find { _1.name == NAME } or return nil
      store = m.klass
      return nil unless defined?(::ActionDispatch::Session::ActiveRecordStore) && store.equal?(::ActionDispatch::Session::ActiveRecordStore)
      k = store.session_class
      return nil unless k.equal?(::ActiveRecord::SessionStore::Session) && k.table_name.match?(/\A[a-z_][a-z0-9_]*\z/) && k.data_column_name == "data" && [nil, :marshal].include?(k.serializer)
      o = Rails.application.config.session_options.to_h
      return nil unless (o.keys - %i[key secure httponly expire_after same_site path cookie_only]).empty?
      return nil unless [nil, true].include?(o[:cookie_only]) && [nil, "/"].include?(o[:path]) && [nil, :lax, "lax"].include?(o[:same_site])
      return nil unless Rails.application.config.action_dispatch.cookies_same_site_protection.to_s == "lax"
      long = o[:expire_after]
      return nil unless long.nil? || (long.respond_to?(:to_i) && long.to_i.positive? && long.to_i == long)
      rest = +""
      rest << "; secure" if o[:secure]
      rest << "; httponly" unless o[:httponly] == false
      rest << "; samesite=lax"
      "#{o[:key]}|#{long.to_i}|#{k.table_name}|#{rest}"
    rescue StandardError
      nil
    end
  end
  class App
    prepend(Module.new do
      def cookie_sessions? = super || !SessionRows.shape.nil?
      def stack
        @kept_stack ||= SessionRows.shape ? super.map { |e| e.name == SessionRows::NAME ? e.dup.tap { _1.name = "ActionDispatch::Session::CookieStore" } : e } : super
      end
      # The options of such a store are its own to have: they are read above, and the cookie is written as they say.
      def own_session_options = SessionRows.shape ? {} : super
    end)
  end
  class Facts
    module Asks
      def self.session_rows(_app) = SessionRows.shape
    end
  end
  module DbSessions
    def around(table, blocked = nil)
      facts.same(["session_rows"], "how sessions are kept")
      super
    end
    def after_open = SessionRows.shape ? "cx.rt.kept_session()?\n" : super
    def main_for(main)
      shape = SessionRows.shape or return super
      name, long, table, rest = shape.split("|", 4)
      super.sub("r.kinds = %KINDS%") { "r.kinds = %KINDS%\nr.kept_name = #{name.inspect}\nr.kept_for = #{long.to_i}\nr.kept_table = #{table.inspect}\nr.kept_rest = #{rest.inspect}" }
           .sub("cx.rt.open(req, conf)?") { "cx.rt.open(req, conf)?\n      cx.rt.kept_session()?" }
    end
  end
  class Compiler
    prepend DbSessions
  end
end
