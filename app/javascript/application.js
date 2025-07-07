// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"
import "channels"

import "utils/global_loader"

if (new URLSearchParams(window.location.search).get('debug') === 'true') {
  window.DEBUG_VIEWS = true;
  console.info('[CreatorHub DEBUG] Debug mode enabled via ?debug=true');
}
