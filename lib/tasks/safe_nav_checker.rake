namespace :check do
    desc "Scan views for unsafe hash access patterns"
    task unsafe_erb: :environment do
      pattern = /(\w+)\s*\[\s*[:'"]\w+['"]\s*\]/
      risky_lines = []
  
      Dir.glob("app/views/**/*.erb").each do |file|
        File.readlines(file).each_with_index do |line, index|
          if pattern.match?(line)
            risky_lines << "#{file}:#{index + 1} — #{line.strip}"
          end
        end
      end
  
      if risky_lines.any?
        puts "\n⚠️  Potential unsafe hash access found:\n\n"
        risky_lines.each { |line| puts "  #{line}" }
        puts "\n💡 Consider replacing with safe access like `.dig(:key)` or `&.`\n\n"
      else
        puts "\n✅ No risky patterns found.\n"
      end
    end
  end
  