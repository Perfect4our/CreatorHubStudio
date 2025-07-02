class UserMemory < ApplicationRecord
  belongs_to :user
  belongs_to :strategy_profile
  
  validates :content, presence: true
  validates :memory_type, presence: true
  
  scope :conversations, -> { where(memory_type: 'conversation') }
  scope :insights, -> { where(memory_type: 'insight') }
  scope :preferences, -> { where(memory_type: 'preference') }
  scope :predictions, -> { where(memory_type: 'prediction') }
  
  def self.add_conversation_memory(user, strategy_profile, user_message, ai_response)
    content = {
      user_message: user_message,
      ai_response: ai_response,
      timestamp: Time.current
    }.to_json
    
    create!(
      user: user,
      strategy_profile: strategy_profile,
      content: content,
      memory_type: 'conversation'
    )
  end
  
  def self.add_insight_memory(user, strategy_profile, insight, context = {})
    content = {
      insight: insight,
      context: context,
      timestamp: Time.current
    }.to_json
    
    create!(
      user: user,
      strategy_profile: strategy_profile,
      content: content,
      memory_type: 'insight'
    )
  end
  
  def parsed_content
    JSON.parse(content) rescue {}
  end
end 