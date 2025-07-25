# Initializes global demo mode flag based on environment variable
module DemoMode
  def self.enabled?
    val = ENV['CREATORHUB_DEMO_MODE']
    return false if val.nil?
    %w[true 1 yes y].include?(val.to_s.strip.downcase)
  end
end 