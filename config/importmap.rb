# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
# ActionCable channels - explicit pins for proper loading
pin "channels", to: "channels/index.js"
pin "channels/consumer", to: "channels/consumer.js"
pin "channels/data_sync_channel", to: "channels/data_sync_channel.js"
pin "channels/live_counter_channel", to: "channels/live_counter_channel.js"
pin "@rails/ujs", to: "https://ga.jspm.io/npm:@rails/ujs@7.1.3/app/assets/javascripts/rails-ujs.js"
pin "@rails/actioncable", to: "actioncable.esm.js"

# React
pin "react", to: "https://ga.jspm.io/npm:react@18.3.1/index.js"
pin "react-dom", to: "https://ga.jspm.io/npm:react-dom@18.3.1/index.js"
pin "react-dom/client", to: "https://ga.jspm.io/npm:react-dom@18.3.1/client.js"
pin "scheduler", to: "https://ga.jspm.io/npm:scheduler@0.23.2/index.js"

# Chart.js
pin "chart.js/auto", to: "https://cdn.jsdelivr.net/npm/chart.js/auto/auto.js"
pin "chart.js", to: "https://cdn.jsdelivr.net/npm/chart.js"
pin "@kurkle/color", to: "https://ga.jspm.io/npm:@kurkle/color@0.3.2/dist/color.esm.js"

# PDF/Image Export
pin "jspdf", to: "https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js"
pin "html2canvas", to: "https://cdnjs.cloudflare.com/ajax/libs/html2canvas/1.4.1/html2canvas.min.js"

# Custom JS
pin_all_from "app/javascript/components", under: "components"
pin_all_from "app/javascript/utils", under: "utils"
