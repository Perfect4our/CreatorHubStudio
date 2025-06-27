# lib/tasks/simulate_prod.rake
namespace :simulate do
  desc "Run the app in production mode locally to catch CSP and JS issues"
  task prod: :environment do
    puts "🏭 Starting production simulation..."
    puts ""
    
    puts "📦 Precompiling assets..."
    system("RAILS_ENV=production bundle exec rails assets:precompile")
    
    if $?.success?
      puts "✅ Assets precompiled successfully"
      puts ""
      
      puts "🚀 Starting Puma in production mode..."
      puts "🌐 Server will be available at: http://localhost:3000"
      puts "🔒 CSP will be active - check console for violations"
      puts "📊 PostHog analytics will load from CDN"
      puts ""
      puts "Press Ctrl+C to stop the server"
      puts ""
      
      # Start Puma in production mode
      system("RAILS_ENV=production bundle exec puma -C config/puma.rb")
    else
      puts "❌ Asset precompilation failed!"
      puts "Check the output above for errors"
      exit 1
    end
  end
  
  desc "Clean up production simulation assets"
  task :clean do
    puts "🧹 Cleaning up production simulation assets..."
    system("bundle exec rails assets:clobber")
    puts "✅ Assets cleaned"
  end
  
  desc "Run production simulation with clean assets"
  task clean_prod: [:clean, :prod]
end 