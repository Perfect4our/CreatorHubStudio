import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="kpi-summary"
export default class extends Controller {
  static targets = ["message"]

  connect() {
    window.addEventListener("summary-loaded", this.handleSummary.bind(this));
  }

  disconnect() {
    window.removeEventListener("summary-loaded", this.handleSummary.bind(this));
  }

  handleSummary(event) {
    const { summary } = event.detail;
    this.render(summary);
  }
  
  render(summary) {
    if(!summary || !summary.views) {
        this.messageTarget.innerHTML = '';
        return;
    }

    const { views } = summary;
    let kpiMessage = 'Your views are holding steady. Keep it up!';
    let kpiColor = 'text-gray-600 dark:text-gray-300';

    if (views.change > 3) {
        kpiMessage = `Nice! Your views are up ${views.change}% from last period.`;
        kpiColor = 'text-green-600 dark:text-green-400';
    } else if (views.change < -3) {
        kpiMessage = `Your views dropped ${Math.abs(views.change)}% compared to last period. Open the AI strategist for help.`;
        kpiColor = 'text-red-600 dark:text-red-400';
    }
    
    this.messageTarget.innerHTML = `<p class="${kpiColor} text-lg font-semibold cursor-pointer hover:underline" data-action="click->kpi-summary#openAIHelp">${kpiMessage}</p>`;
  }

  openAIHelp() {
    const btn = document.getElementById('chat-button');
    if (btn) btn.click();
  }
} 