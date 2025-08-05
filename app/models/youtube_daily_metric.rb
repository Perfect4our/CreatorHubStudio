class YoutubeDailyMetric < ApplicationRecord
  belongs_to :user
  belongs_to :subscription, optional: true # Optional for backward compatibility

  enum :api_status, { pending: 0, success: 1, missing: 2, errored: 3, estimated: 4 }

  validates :analytics_date, presence: true
  validates :api_status, presence: true

  # Public: Retrieve the last 28 days of metrics for a given user, ending on end_date (default yesterday).
  # Returns an Array of YoutubeDailyMetric ordered from oldest to newest.
  def self.get_last_28_days(user:, end_date: Date.yesterday)
    where(user: user)
      .where('analytics_date <= ?', end_date)
      .order(analytics_date: :desc)
      .limit(28)
      .reverse
  end

  # Safe upsert that handles dual unique constraints with retry logic
  def self.safe_upsert(attributes, max_retries: 3)
    attempt = 0
    
    Rails.logger.info "[YT::SafeUpsert] 🔄 Attempting upsert for user_id=#{attributes[:user_id]}, subscription_id=#{attributes[:subscription_id]}, date=#{attributes[:analytics_date]}"
    
    begin
      attempt += 1
      
      # Choose appropriate unique constraint based on data structure
      if attributes[:subscription_id].present?
        result = upsert(attributes, unique_by: [:subscription_id, :analytics_date])
        Rails.logger.info "[YT::SafeUpsert] ✅ Success with subscription constraint (attempt #{attempt})"
        return result
      else
        result = upsert(attributes, unique_by: [:user_id, :analytics_date])
        Rails.logger.info "[YT::SafeUpsert] ✅ Success with user constraint (attempt #{attempt})"
        return result
      end
      
    rescue ActiveRecord::RecordNotUnique, PG::UniqueViolation => e
      Rails.logger.warn "[YT::SafeUpsert] ⚠️ Constraint violation (attempt #{attempt}): #{e.message}"
      
      if attempt < max_retries
        # Try to find and update existing record
        existing = if attributes[:subscription_id].present?
                     # For multi-channel users, prioritize subscription-specific records
                     find_by(subscription_id: attributes[:subscription_id], analytics_date: attributes[:analytics_date]) ||
                     find_by(user_id: attributes[:user_id], analytics_date: attributes[:analytics_date], subscription_id: nil)
                   else
                     find_by(user_id: attributes[:user_id], analytics_date: attributes[:analytics_date])
                   end
        
        if existing
          Rails.logger.info "[YT::SafeUpsert] 🔄 Found existing record #{existing.id}, aggregating data..."
          
          # If it's a multi-channel scenario, aggregate the data instead of overwriting
          if attributes[:subscription_id].present? && existing.subscription_id != attributes[:subscription_id]
            Rails.logger.info "[YT::SafeUpsert] 🔗 Multi-channel aggregation: #{existing.subscription_id} + #{attributes[:subscription_id]}"
            
            # Aggregate metrics from both channels
            aggregated_attrs = {
              views: (existing.views || 0) + (attributes[:views] || 0),
              watch_time_hours: (existing.watch_time_hours || 0) + (attributes[:watch_time_hours] || 0),
              subscribers: (existing.subscribers || 0) + (attributes[:subscribers] || 0),
              revenue: (existing.revenue || 0) + (attributes[:revenue] || 0),
              subscription_id: nil, # Mark as aggregated data
              api_status: 'success', # Mark as successful if we have any data
              error_message: nil,
              updated_at: Time.current
            }
          else
            # Same channel or single channel update
            aggregated_attrs = attributes.except(:created_at)
          end
          
          existing.update!(aggregated_attrs)
          Rails.logger.info "[YT::SafeUpsert] ✅ Updated existing record with aggregated data"
          return existing
        else
          # Wait and retry with backoff
          sleep(0.1 * attempt)
          retry
        end
      else
        Rails.logger.error "[YT::SafeUpsert] ❌ Failed after #{max_retries} attempts: #{e.message}"
        Rails.logger.error "[YT::SafeUpsert] ❌ Attributes: #{attributes.inspect}"
        
        # Log current state for debugging
        existing_records = where(user_id: attributes[:user_id], analytics_date: attributes[:analytics_date])
        Rails.logger.error "[YT::SafeUpsert] 📊 Existing records for user #{attributes[:user_id]}, date #{attributes[:analytics_date]}: #{existing_records.count}"
        existing_records.each do |record|
          Rails.logger.error "[YT::SafeUpsert] 📊   Record #{record.id}: subscription_id=#{record.subscription_id}, views=#{record.views}"
        end
        
        raise e
      end
    end
  end
end 