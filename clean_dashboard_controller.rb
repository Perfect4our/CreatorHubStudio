#!/usr/bin/env ruby

# Read the dashboard controller
content = File.read('app/javascript/controllers/dashboard_controller.js')

# Remove mobile references and related code
content.gsub!(/\/\/ Mobile sidebar functionality is now handled by mobile_sidebar_controller\s*$/, '')
content.gsub!(/\/\/ Sync connection status between main and mobile elements\s*$/, '')
content.gsub!(/\/\/ Still try to setup mobile menu even if there's an error\s*$/, '')
content.gsub!(/\/\/ Mobile sidebar setup moved to mobile_sidebar_controller\s*$/, '')
content.gsub!(/console\.log\('📱 Is mobile\?', window\.innerWidth <= 768\)/, '')
content.gsub!(/const sidebarToggle = document\.getElementById\('mobileSidebarToggle'\)/, '')
content.gsub!(/const toggleBackup = document\.querySelector\('#mobileSidebarToggle'\)/, '')
content.gsub!(/console\.log\('📱 All elements with mobileSidebarToggle:', document\.querySelectorAll\('#mobileSidebarToggle, \[id\*="mobileSidebarToggle"\]'\)\)/, '')
content.gsub!(/console\.log\('📱 Created mobile sidebar backdrop'\)/, '')
content.gsub!(/\/\/ Handle touch events for better mobile responsiveness/, '// Handle touch events')
content.gsub!(/console\.log\('📱 Available mobile togglers:', document\.querySelectorAll\('\.navbar-toggler'\)\)/, '')
content.gsub!(/console\.log\('📱 🔄 Setting up fallback mobile sidebar\.\.\.'\)/, '')
content.gsub!(/console\.log\('📱 Showing mobile sidebar'\)/, '')
content.gsub!(/console\.log\('📱 Hiding mobile sidebar'\)/, '')
content.gsub!(/const mobileStatus = document\.getElementById\('mobile-connection-status-indicator'\)/, '')
content.gsub!(/if \(mainStatus && mobileStatus\) \{/, 'if (mainStatus) {')
content.gsub!(/\/\/ Copy classes from main status to mobile status/, '\/\/ Update connection status')
content.gsub!(/mobileStatus\.className = mainStatus\.className/, '\/\/ Status updated')
content.gsub!(/const mobileDot = mobileStatus\.querySelector\('\.connection-dot'\)/, '')
content.gsub!(/if \(mainDot && mobileDot\) \{/, 'if (mainDot) {')
content.gsub!(/\/\/ Also update mobile dot if it exists/, '\/\/ Update status dot')

# Clean up extra whitespace
content.gsub!(/\n{3,}/, "\n\n")

# Write back the cleaned controller
File.write('app/javascript/controllers/dashboard_controller.js', content)

puts "Dashboard controller mobile references removed!"
