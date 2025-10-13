#!/usr/bin/env ruby

# Read the CSS file
css_content = File.read('app/assets/stylesheets/custom.css')

# Remove mobile CSS sections
mobile_patterns = [
  /\/\* Mobile backdrop.*?\*\//m,
  /\/\* Mobile sidebar bottom section.*?\*\//m,
  /\/\* Mobile Connection Status.*?\*\//m,
  /\/\* Mobile Theme Toggle.*?\*\//m,
  /\/\* Mobile User Section.*?\*\//m,
  /\/\* Mobile Dropdown Content.*?\*\//m,
  /\/\* Dark mode mobile sidebar.*?\*\//m,
  /\/\* Mobile Responsiveness.*?\*\//m,
  /\/\* COMPREHENSIVE MOBILE OPTIMIZATIONS.*?\*\//m,
  /\/\* Mobile touch optimizations.*?\*\//m,
  /\/\* Mobile landscape optimizations.*?\*\//m,
  /\/\* Mobile Responsive Design Enhancements.*?\*\//m,
  /\/\* Mobile sidebar content optimization.*?\*\//m,
  /\/\* Mobile responsiveness for demo indicator.*?\*\//m,
  /\/\* Loading states for mobile.*?\*\//m,
  /\/\* Enhanced error display for mobile.*?\*\//m,
  /\/\* Mobile device-specific styles.*?\*\//m,
  /\/\* Mobile notification system.*?\*\//m,
  /\/\* Mobile notification animations.*?\*\//m,
  /\/\* Mobile TOUCH INTERACTIONS.*?\*\//m,
  /\/\* Mobile auth page optimizations.*?\*\//m,
  /\/\* Mobile navigation improvements.*?\*\//m,
  /\/\* Mobile-specific touch improvements.*?\*\//m,
  /\/\* Mobile chart responsiveness.*?\*\//m,
  /\/\* Mobile table responsiveness.*?\*\//m,
  /\/\* Mobile accordion improvements.*?\*\//m,
  /\/\* Mobile form improvements.*?\*\//m,
  /\/\* Mobile footer.*?\*\//m,
  /\/\* Mobile subscription pages.*?\*\//m,
  /\/\* Mobile videos and analytics pages.*?\*\//m,
  /\/\* Mobile pricing pages.*?\*\//m,
  /\/\* Mobile security badges.*?\*\//m,
  /\/\* Mobile notifications.*?\*\//m,
  /\/\* Mobile connection status.*?\*\//m
]

mobile_patterns.each do |pattern|
  css_content.gsub!(pattern, '')
end

# Remove mobile CSS classes and IDs
mobile_classes = [
  '.mobile-backdrop',
  '.mobile-sidebar-bottom',
  '.mobile-connection-status',
  '.mobile-theme-section',
  '.mobile-user-section',
  '.mobile-dropdown-content',
  '.mobile-dropdown-item',
  '.mobile-dropdown-divider',
  '.mobile-device',
  '.keyboard-open',
  '.ios-device',
  '.android-device',
  '.touch-active',
  '#mobileBackdrop',
  '#mobileSidebarToggle',
  '#mobile-connection-status-indicator',
  '#mobileDarkModeSwitch',
  '#mobileUserDropdown'
]

mobile_classes.each do |class_name|
  css_content.gsub!(Regexp.new(Regexp.escape(class_name) + '\s*{[^}]*}'), '')
end

# Remove mobile media queries
mobile_media_queries = [
  '@media \(max-width: 768px\)',
  '@media \(max-width: 991\.98px\)',
  '@media \(max-width: 767\.98px\)',
  '@media \(max-width: 640px\)',
  '@media \(max-width: 480px\)',
  '@media \(max-width: 1024px\)',
  '@media \(max-width: 1200px\)'
]

mobile_media_queries.each do |query|
  css_content.gsub!(Regexp.new(Regexp.escape(query) + '\s*{[^}]*}'), '')
end

# Remove mobile-related comments
css_content.gsub!(/\/\*.*mobile.*\*\//i, '')
css_content.gsub!(/\/\*.*Mobile.*\*\//i, '')

# Clean up extra whitespace
css_content.gsub!(/\n{3,}/, "\n\n")

# Write back the cleaned CSS
File.write('app/assets/stylesheets/custom.css', css_content)

puts "Mobile CSS removal completed!"
