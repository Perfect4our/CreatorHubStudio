module PagesHelper

  # Convert internal range key to a human-friendly label
  def time_range_label(key)
    case key
    when :last_7    then 'Last 7 Days'
    when :last_28   then 'Last 28 Days'
    when :last_90   then 'Last 90 Days'
    when :last_365  then 'Last 365 Days'
    when :y2025     then 'Year 2025'
    when :y2024     then 'Year 2024'
    else
      'Last 28 Days'
    end
  end

  # Safe JSON serialization for platform videos data
  def safe_videos_json(platform_videos)
    return [] unless platform_videos.present?
    
    safe_videos = []
    
    begin
      platform_videos.each do |platform, videos|
        next unless videos.present?
        
        videos.first(20).each do |video|
          # Build a completely safe video object with only primitive types
          safe_video = {
            "id" => extract_safe_id(video),
            "title" => extract_safe_title(video),
            "view_count" => extract_safe_view_count(video),
            "platform" => platform.to_s,
            "thumbnail_url" => extract_safe_thumbnail(video)
          }
          
          # Only add if all required fields are present
          if safe_video["id"].present? && safe_video["title"].present?
            safe_videos << safe_video
          end
        end
      end
      
      Rails.logger.debug "Generated #{safe_videos.length} safe videos" if Rails.env.development?
      safe_videos
      
    rescue => e
      Rails.logger.error "Error creating safe videos JSON: #{e.message}"
      Rails.logger.error e.backtrace.first(3).join("\n")
      []
    end
  end

  private

  def extract_safe_id(video)
    if video.respond_to?(:id)
      video.id.to_s
    elsif video.is_a?(Hash)
      (video[:video_id] || video['video_id'] || video[:id] || video['id'] || 'unknown').to_s
    else
      'unknown'
    end
  end

  def extract_safe_title(video)
    title = if video.respond_to?(:title)
      video.title || video.try(:video_title)
    elsif video.is_a?(Hash)
      video[:title] || video['title']
    end
    
    # Clean the title to be JSON-safe
    if title.present?
      title.to_s.gsub(/["'\\]/, '').gsub(/[^\w\s\-_.,!?():\/&]/, '').strip[0, 100]
    else
      'Untitled'
    end
  end

  def extract_safe_view_count(video)
    if video.respond_to?(:view_count)
      video.view_count.to_i
    elsif video.respond_to?(:views)
      video.views.to_i
    elsif video.is_a?(Hash)
      (video[:view_count] || video['view_count'] || video[:views] || video['views'] || 0).to_i
    else
      0
    end
  end

  def extract_safe_thumbnail(video)
    thumbnail = if video.respond_to?(:thumbnail_url)
      video.thumbnail_url
    elsif video.is_a?(Hash)
      video[:thumbnail_url] || video['thumbnail_url']
    end
    
    thumbnail.present? ? thumbnail.to_s : nil
  end

  # Helper to safely generate and validate JSON for JavaScript (legacy - prefer direct .to_json)
  def safe_json_for_js(data)
    return "[]" if data.blank?
    
    begin
      json_string = data.to_json
      # Validate by parsing it back
      JSON.parse(json_string)
      escape_javascript(json_string)
    rescue => e
      Rails.logger.error "JSON validation failed: #{e.message}"
      Rails.logger.error "Data: #{data.inspect}"
      escape_javascript([].to_json)
    end
  end
end
