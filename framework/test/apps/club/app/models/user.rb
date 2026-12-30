class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :articles
  has_many :received, through: :articles, source: :comments

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  def name = email_address.split("@").first.capitalize
end
