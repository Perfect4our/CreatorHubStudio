namespace :ai_cache do
  desc "Clean up expired AI cache entries"
  task cleanup: :environment do
    puts "🧹 Starting AI cache cleanup..."
    
    begin
      # Run the cleanup job
      AiCacheCleanupJob.perform_now
      
      # Display summary statistics
      total_entries = AiCacheEntry.count
      active_entries = AiCacheEntry.active.count
      puts "✅ Cleanup completed successfully!"
      puts "📊 Cache Summary:"
      puts "   - Total entries: #{total_entries}"
      puts "   - Active entries: #{active_entries}"
      puts "   - Expired entries removed: #{total_entries - active_entries}"
      
    rescue => e
      puts "❌ Cleanup failed: #{e.message}"
      exit 1
    end
  end

  desc "Display AI cache statistics"
  task stats: :environment do
    puts "📊 AI Cache Statistics"
    puts "=" * 50
    
    total_entries = AiCacheEntry.count
    active_entries = AiCacheEntry.active.count
    expired_entries = AiCacheEntry.expired.count
    total_hits = AiCacheEntry.sum(:hit_count)
    total_cost_saved = AiCacheEntry.sum { |entry| entry.cost_savings }
    
    puts "Total Entries: #{total_entries}"
    puts "Active Entries: #{active_entries}"
    puts "Expired Entries: #{expired_entries}"
    puts "Total Cache Hits: #{total_hits}"
    puts "Total Cost Saved: $#{total_cost_saved.round(4)}"
    puts ""
    
    # Stats by prompt type
    puts "Statistics by Prompt Type:"
    puts "-" * 30
    
    AiCacheEntry.group(:prompt_type).group_by(&:prompt_type).each do |type, entries|
      count = entries.count
      hits = entries.sum(&:hit_count)
      cost_saved = entries.sum(&:cost_savings)
      avg_efficiency = entries.map(&:efficiency_score).sum / [count, 1].max
      
      puts "#{type.capitalize}:"
      puts "  Entries: #{count}"
      puts "  Hits: #{hits}"
      puts "  Cost Saved: $#{cost_saved.round(4)}"
      puts "  Avg Efficiency: #{avg_efficiency.round(2)}"
      puts ""
    end
    
    # Top performing entries
    puts "Top 5 Most Hit Cache Entries:"
    puts "-" * 30
    
    AiCacheEntry.order(hit_count: :desc).limit(5).each_with_index do |entry, index|
      puts "#{index + 1}. #{entry.prompt_type} (#{entry.hit_count} hits, $#{entry.cost_savings.round(4)} saved)"
    end
  end

  desc "Optimize cache performance by analyzing patterns"
  task optimize: :environment do
    puts "🔧 Analyzing cache performance patterns..."
    
    # Find low-performing entries
    low_performers = AiCacheEntry.where('hit_count < ? AND created_at < ?', 1, 7.days.ago).count
    
    # Find high-performing entries
    high_performers = AiCacheEntry.where('hit_count > ?', 5).count
    
    # Calculate overall efficiency
    total_possible_hits = AiCacheEntry.sum { |e| e.hit_count + 1 }
    actual_hits = AiCacheEntry.sum(:hit_count)
    efficiency = total_possible_hits > 0 ? (actual_hits.to_f / total_possible_hits * 100) : 0
    
    puts "📈 Cache Performance Analysis:"
    puts "Low Performers (< 1 hit, > 7 days old): #{low_performers}"
    puts "High Performers (> 5 hits): #{high_performers}"
    puts "Overall Cache Efficiency: #{efficiency.round(2)}%"
    puts ""
    
    # Recommendations
    puts "💡 Optimization Recommendations:"
    
    if low_performers > total_possible_hits * 0.2
      puts "- Consider running cleanup to remove #{low_performers} low-performing entries"
      puts "  Command: rails ai_cache:cleanup"
    end
    
    if efficiency < 30
      puts "- Cache efficiency is low (#{efficiency.round(2)}%). Consider:"
      puts "  • Reviewing prompt optimization strategies"
      puts "  • Adjusting cache expiry times"
      puts "  • Improving similarity detection algorithms"
    end
    
    if high_performers > 0
      puts "- #{high_performers} entries are performing well. Consider:"
      puts "  • Analyzing successful patterns for replication"
      puts "  • Extending cache duration for high-performers"
    end
    
    puts "✅ Analysis complete!"
  end

  desc "Reset AI cache (WARNING: This will delete all cache entries)"
  task reset: :environment do
    print "⚠️  This will delete ALL AI cache entries. Are you sure? (y/N): "
    
    unless STDIN.gets.chomp.downcase == 'y'
      puts "Operation cancelled."
      exit 0
    end
    
    puts "🗑️  Deleting all AI cache entries..."
    deleted_count = AiCacheEntry.count
    AiCacheEntry.delete_all
    
    puts "✅ Reset complete! Deleted #{deleted_count} entries."
  end
end
