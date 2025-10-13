#!/usr/bin/env ruby

# Read the CSS file
css_content = File.read('app/assets/stylesheets/custom.css')

# Remove remaining mobile CSS sections
css_content.gsub!(/@keyframes mobile-notification-slide-in\s*{[^}]*}/m, '')
css_content.gsub!(/\.mobile-connection-status[^}]*}/m, '')
css_content.gsub!(/\.mobile-theme-section[^}]*}/m, '')
css_content.gsub!(/\.mobile-user-header[^}]*}/m, '')
css_content.gsub!(/\.mobile-user-dropdown[^}]*}/m, '')
css_content.gsub!(/\.mobile-dropdown-item[^}]*}/m, '')
css_content.gsub!(/\[data-theme="dark"\]\s*\.mobile-[^{]*{[^}]*}/m, '')

# Remove lines that only contain mobile references
css_content.gsub!(/^\s*\.mobile-[^{]*{\s*$/, '')
css_content.gsub!(/^\s*\.mobile-[^{]*\s*$/, '')

# Clean up extra whitespace
css_content.gsub!(/\n{3,}/, "\n\n")

# Write back the cleaned CSS
File.write('app/assets/stylesheets/custom.css', css_content)

puts "Remaining mobile CSS removal completed!"
