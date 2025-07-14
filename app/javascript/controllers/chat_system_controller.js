import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["chatWindow", "toggleButton", "messages", "input", "profileSelect", "memoryCount", "coachContent", "videoUrlInput", "manualVideoTitle", "manualVideoDescription", "predictionResult", "notificationBadge", "scrollButton"];

  connect() {
    this.isOpen = false;
    this.hasNotified = false;
    this.currentProfileId = null;
    this.activeTab = 'chat';
    this.quickActionsExpanded = true;
    this.bindEvents();
    this.loadChatProfiles();
    this.initScrolling();
    this.chatWindowTarget.classList.add('hidden');
  }

  disconnect() {
    // Clean up listeners if controller is ever removed from the DOM
  }

  bindEvents() {
    const chatToggleButton = document.getElementById('chat-toggle-button');
    if (chatToggleButton) chatToggleButton.addEventListener('click', () => this.toggleChat());

    const closeButton = document.getElementById('chat-close-btn');
    if (closeButton) closeButton.addEventListener('click', () => this.toggleChat());

    const chatTab = document.getElementById('chat-tab');
    if (chatTab) chatTab.addEventListener('click', () => this.switchTab('chat'));

    const coachingTab = document.getElementById('coaching-tab');
    if (coachingTab) coachingTab.addEventListener('click', () => this.switchTab('coaching'));
    
    const sendButton = document.getElementById('send-btn');
    if (sendButton) sendButton.addEventListener('click', () => this.sendMessage());

    const chatInput = document.getElementById('chat-input');
    if (chatInput) {
      chatInput.addEventListener('keypress', (e) => {
        if (e.key === 'Enter' && !e.shiftKey) {
          e.preventDefault();
          this.sendMessage();
        }
      });
      chatInput.addEventListener('input', (e) => this.autoResize(e.target));
    }

    const quickActionsHeader = document.getElementById('quick-actions-header');
    if(quickActionsHeader) quickActionsHeader.addEventListener('click', (e) => {
        e.stopPropagation();
        this.toggleQuickActions();
    });

    document.querySelectorAll('.quick-action-btn').forEach(btn => {
         btn.addEventListener('click', (e) => {
             e.stopPropagation();
             this.handleQuickAction(btn.dataset.action);
         });
     });

    const closePredictionModal = document.getElementById('close-prediction-modal');
    if(closePredictionModal) closePredictionModal.addEventListener('click', () => this.closeModal('video-prediction-modal'));
    
    const cancelPrediction = document.getElementById('cancel-prediction');
    if(cancelPrediction) cancelPrediction.addEventListener('click', () => this.closeModal('video-prediction-modal'));

    const analyzeVideoBtn = document.getElementById('analyze-video-btn');
    if(analyzeVideoBtn) analyzeVideoBtn.addEventListener('click', () => this.analyzeVideo());

    const getCoachingBtn = document.getElementById('get-coaching-btn');
    if(getCoachingBtn) getCoachingBtn.addEventListener('click', () => this.getCoachingInsights());
    
    const videoPredictionModal = document.getElementById('video-prediction-modal');
    if(videoPredictionModal) videoPredictionModal.addEventListener('click', (e) => {
        if (e.target.id === 'video-prediction-modal') {
          this.closeModal('video-prediction-modal');
        }
    });
  }

  // ------------------------------------------------------------
  // UI: Open / Close
  // ------------------------------------------------------------
  toggleChat() {
    this.isOpen = !this.isOpen;
    this.chatWindowTarget.classList.toggle('hidden');
    this.chatWindowTarget.classList.toggle('visible');

    if (this.isOpen) {
      this.toggleButtonTarget.innerHTML = '&times;';
      this.toggleButtonTarget.style.fontSize = '40px';
      // Wait one tick so the element is rendered before scrolling
      setTimeout(() => this.scrollToBottomSmooth(), 50);
      if (this.hasInputTarget) this.inputTarget.focus();
    } else {
      this.toggleButtonTarget.innerHTML = '🧠';
      this.toggleButtonTarget.style.fontSize = '28px';
      if (this.hasScrollButtonTarget) this.scrollButtonTarget.style.display = 'none';
    }
  }

  closeChat(event) {
    if (this.isOpen) {
      // If we clicked outside the chat window AND the toggle button, close the chat.
      if (!this.chatWindowTarget.contains(event.target) && !this.toggleButtonTarget.contains(event.target)) {
        this.isOpen = false;
        this.chatWindowTarget.classList.add('hidden');
        this.chatWindowTarget.classList.remove('visible');
        this.toggleButtonTarget.innerHTML = '🧠';
        this.toggleButtonTarget.style.fontSize = '28px';
      }
    }
  }

  switchTab(tabName) {
    this.activeTab = tabName;
    
    const chatTab = document.getElementById('chat-tab');
    const coachingTab = document.getElementById('coaching-tab');
    const chatContent = document.getElementById('chat-messages-tab');
    const coachingContent = document.getElementById('coaching-messages-tab');
    
    if (tabName === 'chat') {
      chatTab.style.color = 'white';
      chatTab.style.borderBottomColor = '#667eea';
      coachingTab.style.color = '#888';
      coachingTab.style.borderBottomColor = 'transparent';
      chatContent.style.display = 'flex';
      coachingContent.style.display = 'none';
    } else {
      coachingTab.style.color = 'white';
      coachingTab.style.borderBottomColor = '#667eea';
      chatTab.style.color = '#888';
      chatTab.style.borderBottomColor = 'transparent';
      chatContent.style.display = 'none';
      coachingContent.style.display = 'flex';
    }
  }

  sendMessage() {
    const input = document.getElementById('chat-input');
    const message = input.value.trim();
    if (!message) return;
    
    this.addMessage(message, 'user');
    input.value = '';
    this.autoResize(input);
    this.showTypingIndicator();
    
    fetch('/chat', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content
      },
      body: JSON.stringify({
        message: message,
        strategy_profile_id: this.currentProfileId
      })
    })
    .then(response => response.json())
    .then(data => {
      this.hideTypingIndicator();
      if (data.response) {
        this.addMessage(data.response, 'ai');
        if (data.profile_name) {
          document.getElementById('current-profile-name').textContent = data.profile_name;
          this.currentProfileId = data.profile_id;
        }
      } else if (data.error) {
        this.addMessage(`❌ **Error:** ${data.error}`, 'ai');
      }
      setTimeout(() => document.getElementById('chat-input')?.focus(), 100);
    })
    .catch(error => {
      this.hideTypingIndicator();
      console.error('Chat API error:', error);
      this.addMessage('❌ **Connection Error:** Unable to connect right now. Please try again.', 'ai');
      setTimeout(() => document.getElementById('chat-input')?.focus(), 100);
    });
  }

  addMessage(message, sender) {
    const chatMessages = document.getElementById('chat-messages');
    const messageDiv = document.createElement('div');
    
    if (sender === 'user') {
      messageDiv.style.cssText = `
        margin-bottom: 15px; padding: 15px; background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
        color: white; border-radius: 18px 18px 5px 18px; max-width: 85%; margin-left: auto;
        font-size: 14px; line-height: 1.4; box-shadow: 0 4px 12px rgba(102, 126, 234, 0.3);
      `;
      messageDiv.textContent = message;
    } else {
      messageDiv.style.cssText = `
        margin-bottom: 15px; padding: 15px; background: linear-gradient(135deg, #2a2a2a 0%, #3a3a3a 100%);
        color: white; border-radius: 18px 18px 18px 5px; max-width: 85%; margin-right: auto;
        font-size: 14px; line-height: 1.4; border-left: 4px solid #667eea;
      `;
      messageDiv.innerHTML = this.formatMarkdown(message);
    }
    
    chatMessages.appendChild(messageDiv);
    this.scrollToBottomSmooth();
  }

  formatMarkdown(text) {
    return text
      .replace(/\*\*(.*?)\*\*/g, '<strong>$1</strong>')
      .replace(/\*(.*?)\*/g, '<em>$1</em>')
      .replace(/\n/g, '<br>');
  }

  showTypingIndicator() {
    const indicator = document.createElement('div');
    indicator.id = 'typing-indicator';
    indicator.style.cssText = `
      padding: 15px; margin-bottom: 15px; background: #2a2a2a; border-radius: 18px;
      max-width: 85%; color: #888; font-size: 14px;
    `;
    indicator.innerHTML = '🤖 AI is thinking...';
    document.getElementById('chat-messages').appendChild(indicator);
    this.scrollToBottomSmooth();
  }

  hideTypingIndicator() {
    const indicator = document.getElementById('typing-indicator');
    if (indicator) indicator.remove();
  }

  autoResize(textarea) {
    textarea.style.height = 'auto';
    textarea.style.height = Math.max(48, Math.min(textarea.scrollHeight, 100)) + 'px';
  }

  // ------------------------------------------------------------
  // Scrolling helpers
  // ------------------------------------------------------------
  scrollToBottomSmooth() {
    if (this.hasMessagesTarget) {
      this.messagesTarget.scrollTo({ top: this.messagesTarget.scrollHeight, behavior: 'smooth' });
    }
  }

  // Scroll button visibility + debounce
  initScrolling() {
    if (!this.hasMessagesTarget || !this.hasScrollButtonTarget) return;

    const messages = this.messagesTarget;
    const button = this.scrollButtonTarget;

    const toggleButtonVisibility = () => {
      const atBottom = messages.scrollHeight - messages.scrollTop <= messages.clientHeight + 50;
      button.style.display = atBottom ? 'none' : 'flex';
    };

    const debouncedToggle = this.debounce(toggleButtonVisibility, 100);

    messages.addEventListener('scroll', debouncedToggle);
    // Initialise state
    toggleButtonVisibility();
  }

  // Generic debounce helper
  debounce(fn, delay = 100) {
    let t;
    return (...args) => {
      clearTimeout(t);
      t = setTimeout(() => fn.apply(this, args), delay);
    };
  }

  loadChatProfiles() {
    fetch('/chat/profiles')
      .then(response => response.json())
      .then(data => {
        if (data.default_profile_id) {
          this.currentProfileId = data.default_profile_id;
        }
      })
      .catch(error => console.error('Error loading profiles:', error));
  }
  
  handleQuickAction(action) {
    const quickActionMessages = {
        'predict': '🎬 Analyze a video and predict its performance.',
        'compare': '🔄 Compare my recent videos and analyze performance differences',
        'analytics': '📊 Give me insights on my current analytics and performance trends',
        'trending': '🔥 What are the trending topics I should consider for my next content?'
    };

    if (action === 'predict') {
        this.showModal('video-prediction-modal');
    } else if (quickActionMessages[action]) {
        this.addMessage(quickActionMessages[action], 'user');
        // Use a timeout to ensure the user message appears before the AI response is triggered
        setTimeout(() => this.sendMessage(), 50);
    }
  }

  analyzeVideo() {
    const title = document.getElementById('video-title-input').value || '';
    const url = document.getElementById('video-url-input').value || '';
    const description = document.getElementById('video-description-input').value || '';
    
    if (!title && !url) {
      alert('Please enter a video title or URL');
      return;
    }
    
    this.closeModal('video-prediction-modal');
    if (!this.chatOpen) this.toggleChat();
    
    let message = '🎬 Video Prediction Request\\n\\n';
    if (url) message += 'URL: ' + url + '\\n';
    if (title) message += 'Title: ' + title + '\\n';
    if (description) message += 'Description: ' + description + '\\n';
    message += '\\nPlease analyze this video and provide detailed performance predictions.';
    
    this.addMessage(message, 'user');
    this.sendMessage(); // Trigger the actual API call now
    
    document.getElementById('video-title-input').value = '';
    document.getElementById('video-url-input').value = '';
    document.getElementById('video-description-input').value = '';
  }
  
  getCoachingInsights() {
    fetch(`/chat/coaching_notifications?strategy_profile_id=${this.currentProfileId || ''}`)
      .then(response => response.json())
      .then(data => {
        this.switchTab('chat');
        if (data.insights) {
          this.addMessage(`🔔 **Coaching Insights** (Based on ${data.analytics_period || 'recent performance'})\\n\\n${data.insights}`, 'ai');
        } else if (data.error) {
          this.addMessage(`❌ **Error:** ${data.error}`, 'ai');
        }
      })
      .catch(error => {
        console.error('Coaching error:', error);
        this.addMessage('❌ **Connection Error:** Unable to get coaching insights.', 'ai');
      });
  }

  showModal(modalId) {
    const modal = document.getElementById(modalId);
    if(modal) modal.style.display = 'flex';
  }

  closeModal(modalId) {
    const modal = document.getElementById(modalId);
    if(modal) modal.style.display = 'none';
  }

  toggleQuickActions() {
    const content = document.getElementById('quick-actions-content');
    const toggle = document.getElementById('quick-actions-toggle');
    this.quickActionsExpanded = !this.quickActionsExpanded;
    
    if (content && toggle) {
      if (this.quickActionsExpanded) {
        content.style.display = 'block';
        toggle.innerHTML = '▼';
      } else {
        content.style.display = 'none';
        toggle.innerHTML = '▶';
      }
    }
  }

  scrollToBottom() {
    if (this.hasMessagesTarget) {
      this.messagesTarget.scrollTop = this.messagesTarget.scrollHeight;
    }
  }

  // Helper to get CSRF token
  getCsrfToken() {
    return document.querySelector('meta[name="csrf-token"]').content;
  }

  // ------------------------------------------------------------
  // Keyboard handling
  // ------------------------------------------------------------
  handleKeydown(event) {
    if (event.key === 'Enter' && !event.shiftKey) {
      event.preventDefault();
      this.sendMessage();
    }
  }
} 