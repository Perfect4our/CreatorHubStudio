class StrategyProfile < ApplicationRecord
  belongs_to :user
  has_many :user_memories, dependent: :destroy
  
  validates :name, presence: true
  validates :user_id, presence: true
  
  scope :default_for_user, ->(user) { where(user: user, is_default: true) }
  
  def self.find_or_create_default_for_user(user)
    default_profile = default_for_user(user).first
    
    unless default_profile
      default_profile = create!(
        user: user,
        name: "Main Channel",
        description: "Primary content strategy profile",
        is_default: true
      )
    end
    
    default_profile
  end
  
  def add_memory(content, memory_type = 'conversation', metadata = {})
    user_memories.create!(
      user: user,
      content: content,
      memory_type: memory_type,
      metadata: metadata
    )
  end
  
  def recent_memories(limit = 10)
    user_memories.order(created_at: :desc).limit(limit)
  end
  
  def memory_count
    user_memories.count
  end
  
  def memory_summary
    return "No conversations yet" unless user_memories.any?
    
    recent_count = recent_memories(3).count
    total_count = memory_count
    
    "#{total_count} total memories, #{recent_count} recent conversations"
  end
end 