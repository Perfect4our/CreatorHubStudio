import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["chatWindow", "toggleButton", "messages", "input", "profileSelect", "memoryCount", "coachContent", "videoUrlInput", "manualVideoTitle", "manualVideoDescription", "predictionResult", "notificationBadge", "scrollButton"]

  connect() {
    console.log('🧠 Chat system controller connected');
    this.isOpen = false;
    this.hasNotified = false;
    this.currentProfileId = null;
    this.activeTab = 'chat';
    this.quickActionsExpanded = true;
    this.loadChatProfiles();
    this.initScrolling();
    this.chatWindowTarget.classList.add('hidden');
    console.log('🧠 Chat window initialized with hidden class');
    
    // Set up click-outside-to-close functionality
    this.setupClickOutside();
    
    // Load existing conversation if available
    this.loadExistingConversation();
  }

  disconnect() {
    // Clean up listeners if controller is ever removed from the DOM
  }

  // Note: Using Stimulus data-action attributes for clean event handling

  // ------------------------------------------------------------
  // UI: Open / Close
  // ------------------------------------------------------------
  toggleChat() {
    console.log('🧠 toggleChat called, current isOpen:', this.isOpen);
    this.isOpen = !this.isOpen;
    console.log('🧠 toggling to isOpen:', this.isOpen);

    if (this.isOpen) {
      console.log('🧠 Opening chat - removing hidden, adding open');
      this.chatWindowTarget.classList.remove('hidden');
      this.chatWindowTarget.classList.add('open');
      console.log('🧠 Chat window classes after opening:', this.chatWindowTarget.className);
      // Auto-scroll to bottom and focus input
      setTimeout(() => {
        this.scrollToBottomSmooth();
        if (this.hasInputTarget) this.inputTarget.focus();
      }, 100);
    } else {
      this.closeChat();
    }
  }



  switchTab(event) {
    const tabName = event.currentTarget.dataset.tab;
    console.log('🔄 Switching to tab:', tabName);
    this.currentTab = tabName;
    
    // Update tab buttons
    const chatTab = document.getElementById('chat-tab');
    const coachingTab = document.getElementById('coaching-tab');
    
    if (chatTab && coachingTab) {
      chatTab.classList.toggle('active', tabName === 'chat');
      coachingTab.classList.toggle('active', tabName === 'coaching');
      console.log('🔄 Tab buttons updated:', {
        chatActive: chatTab.classList.contains('active'),
        coachingActive: coachingTab.classList.contains('active')
      });
    }
    
    // Update tab content
    const chatContent = document.getElementById('chat-content');
    const coachingContent = document.getElementById('coaching-content');
    
    if (chatContent && coachingContent) {
      chatContent.classList.toggle('active', tabName === 'chat');
      coachingContent.classList.toggle('active', tabName === 'coaching');
      console.log('🔄 Tab content updated:', {
        chatContentActive: chatContent.classList.contains('active'),
        coachingContentActive: coachingContent.classList.contains('active')
      });
    }
  }
  
  // Handle keyboard events (called via data-action)
  handleKeydown(event) {
    if (event.key === 'Enter' && !event.shiftKey) {
      event.preventDefault();
      this.sendMessage();
    }
  }
  
  // Auto-resize textarea (called via data-action)
  autoResize(event) {
    const textarea = event.target;
    textarea.style.height = 'auto';
    textarea.style.height = textarea.scrollHeight + 'px';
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
    if (!chatMessages) return;
    
    // Create message container
    const messageDiv = document.createElement('div');
    messageDiv.className = `message ${sender}`;
    
    // Create avatar
    const avatar = document.createElement('div');
    avatar.className = 'message-avatar';
    avatar.textContent = sender === 'user' ? '👤' : '🧠';
    
    // Create content
    const content = document.createElement('div');
    content.className = 'message-content';
    
    if (sender === 'user') {
      content.textContent = message;
    } else {
      content.innerHTML = this.formatMarkdown(message);
    }
    
    // Assemble message
    messageDiv.appendChild(avatar);
    messageDiv.appendChild(content);
    chatMessages.appendChild(messageDiv);
    this.scrollToBottomSmooth();
    
    // Save conversation after adding message
    this.saveConversation();
  }

  // Show/hide typing indicator
  showTypingIndicator() {
    const indicator = document.getElementById('typing-indicator');
    if (indicator) {
      indicator.classList.add('show');
      this.scrollToBottomSmooth();
    }
  }
  
  hideTypingIndicator() {
    const indicator = document.getElementById('typing-indicator');
    if (indicator) {
      indicator.classList.remove('show');
    }
  }
  
  // Scroll to bottom
  scrollToBottom() {
    const chatMessages = document.getElementById('chat-messages');
    if (chatMessages) {
      chatMessages.scrollTop = chatMessages.scrollHeight;
    }
  }

  formatMarkdown(text) {
    return text
      .replace(/\*\*(.*?)\*\*/g, '<strong>$1</strong>')
      .replace(/\*(.*?)\*/g, '<em>$1</em>')
      .replace(/\n/g, '<br>');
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
        // Switch to chat tab to show the coaching insights
        this.currentTab = 'chat';
        const chatTab = document.getElementById('chat-tab');
        const coachingTab = document.getElementById('coaching-tab');
        const chatContent = document.getElementById('chat-content');
        const coachingContent = document.getElementById('coaching-content');
        
        if (chatTab && coachingTab && chatContent && coachingContent) {
          chatTab.classList.add('active');
          coachingTab.classList.remove('active');
          chatContent.classList.add('active');
          coachingContent.classList.remove('active');
        }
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

  // Quick Action Methods
  predictVideo() {
    console.log('🧪 Predict Video action triggered');
    this.ensureChatTab();
    const message = "🧪 **Video Prediction Request**\\n\\nI'd like to analyze and predict the performance of a video. Please help me with:\\n\\n• Performance forecasting\\n• Optimization recommendations\\n• Best publishing strategies\\n• Expected engagement metrics\\n\\nWhat video would you like me to analyze?";
    this.sendQuickActionMessage(message, '🧪 Predict Video');
  }

  compareVideos() {
    console.log('🔄 Compare Videos action triggered');
    this.ensureChatTab();
    const message = "🔄 **Video Comparison Analysis**\\n\\nI'd like to compare multiple videos to understand:\\n\\n• Performance differences\\n• What made certain videos successful\\n• Content strategy insights\\n• Audience engagement patterns\\n\\nWhich videos would you like me to compare?";
    this.sendQuickActionMessage(message, '🔄 Compare Videos');
  }

  getAnalytics() {
    console.log('📊 Analytics action triggered');
    this.ensureChatTab();
    const message = "📊 **Analytics Deep Dive**\\n\\nLet me analyze your channel performance and provide insights on:\\n\\n• Subscriber growth trends\\n• View patterns and engagement\\n• Content performance analysis\\n• Optimization opportunities\\n• Revenue and monetization insights\\n\\nAnalyzing your latest data...";
    this.sendQuickActionMessage(message, '📊 Analytics Insights');
  }

  getTrending() {
    console.log('🔥 Trending action triggered');
    this.ensureChatTab();
    const message = "🔥 **Trending Topics Analysis**\\n\\nLet me help you discover what's trending right now:\\n\\n• Hot topics in your niche\\n• Viral content patterns\\n• Trending hashtags and keywords\\n• Optimal content timing\\n• Competitor trending analysis\\n\\nResearching current trends...";
    this.sendQuickActionMessage(message, '🔥 Trending Analysis');
  }

  // Helper method to ensure we're on the chat tab
  ensureChatTab() {
    if (this.currentTab !== 'chat') {
      this.currentTab = 'chat';
      const chatTab = document.getElementById('chat-tab');
      const coachingTab = document.getElementById('coaching-tab');
      const chatContent = document.getElementById('chat-content');
      const coachingContent = document.getElementById('coaching-content');
      
      if (chatTab && coachingTab && chatContent && coachingContent) {
        chatTab.classList.add('active');
        coachingTab.classList.remove('active');
        chatContent.classList.add('active');
        coachingContent.classList.remove('active');
      }
    }
  }

  // Helper method to send quick action messages
  sendQuickActionMessage(message, actionType) {
    // Add user message to show what action was triggered
    this.addMessage(actionType, 'user');
    
    // Show typing indicator
    this.showTypingIndicator();
    
    // Send to ChatGPT using the same API call as sendMessage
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
      } else if (data.error) {
        this.addMessage(`❌ **Error:** ${data.error}`, 'ai');
      }
    })
    .catch(error => {
      console.error('Quick action error:', error);
      this.hideTypingIndicator();
      this.addMessage('❌ **Connection Error:** Unable to process your request.', 'ai');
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

  // Set up click outside to close functionality
  setupClickOutside() {
    document.addEventListener('click', (event) => {
      // Only close if chat is open
      if (!this.isOpen) return;
      
      // Don't close if clicking inside the chat window or toggle button
      const chatWindow = this.chatWindowTarget;
      const toggleButton = this.toggleButtonTarget;
      
      if (chatWindow.contains(event.target) || toggleButton.contains(event.target)) {
        return;
      }
      
      // Close the chat
      console.log('🧠 Clicking outside chat - closing');
      this.closeChat();
    });
  }

  // Save conversation to localStorage
  saveConversation() {
    const messagesContainer = document.getElementById('chat-messages');
    if (!messagesContainer) return;
    
    const messages = Array.from(messagesContainer.querySelectorAll('.message')).map(msg => {
      const isUser = msg.classList.contains('user');
      const content = msg.querySelector('.message-content')?.innerHTML || '';
      return { type: isUser ? 'user' : 'ai', content: content };
    });
    
    localStorage.setItem('chat_conversation', JSON.stringify(messages));
    console.log('🧠 Conversation saved to localStorage', messages.length, 'messages');
  }

  // Load existing conversation from localStorage
  loadExistingConversation() {
    const savedConversation = localStorage.getItem('chat_conversation');
    if (!savedConversation) return;
    
    try {
      const messages = JSON.parse(savedConversation);
      console.log('🧠 Loading saved conversation:', messages.length, 'messages');
      
      // Clear existing welcome message if present
      const messagesContainer = document.getElementById('chat-messages');
      if (messagesContainer) {
        messagesContainer.innerHTML = '';
        
        // Restore messages
        messages.forEach(msg => {
          this.addMessageFromStorage(msg.content, msg.type);
        });
        
        this.scrollToBottom();
      }
    } catch (error) {
      console.error('🧠 Error loading conversation:', error);
      localStorage.removeItem('chat_conversation'); // Clear corrupted data
    }
  }

  // Add message from storage (without saving back to storage)
  addMessageFromStorage(message, sender) {
    const chatMessages = document.getElementById('chat-messages');
    if (!chatMessages) return;
    
    const messageDiv = document.createElement('div');
    messageDiv.className = `message ${sender}`;
    
    const avatar = document.createElement('div');
    avatar.className = 'message-avatar';
    avatar.textContent = sender === 'user' ? '👤' : '🧠';
    
    const content = document.createElement('div');
    content.className = 'message-content';
    content.innerHTML = message; // Use innerHTML since we saved it that way
    
    if (sender === 'user') {
      messageDiv.appendChild(content);
      messageDiv.appendChild(avatar);
    } else {
      messageDiv.appendChild(avatar);
      messageDiv.appendChild(content);
    }
    
    chatMessages.appendChild(messageDiv);
  }

  // Close chat helper
  closeChat() {
    this.isOpen = false;
    this.chatWindowTarget.classList.remove('open');
    this.chatWindowTarget.classList.add('hidden');
    this.saveConversation(); // Save when closing
    console.log('🧠 Chat closed and conversation saved');
  }

  // Clear conversation (only on logout/refresh)
  clearConversation() {
    localStorage.removeItem('chat_conversation');
    console.log('🧠 Conversation cleared from storage');
  }
  
  // Close chat helper
  closeChat() {
    console.log('🧠 Closing chat - removing open, adding hidden');
    this.isOpen = false;
    this.chatWindowTarget.classList.remove('open');
    this.chatWindowTarget.classList.add('hidden');
    this.saveConversation(); // Save when closing
    console.log('🧠 Chat closed and conversation saved');
  }

  // Set up click outside to close functionality
  setupClickOutside() {
    document.addEventListener('click', (event) => {
      // Only close if chat is open
      if (!this.isOpen) return;
      
      // Don't close if clicking inside the chat window or toggle button
      const chatWindow = this.chatWindowTarget;
      const toggleButton = this.toggleButtonTarget;
      
      if (chatWindow.contains(event.target) || toggleButton.contains(event.target)) {
        return;
      }
      
      // Close the chat
      console.log('🧠 Clicking outside chat - closing');
      this.closeChat();
    });
  }

  // Save conversation to localStorage
  saveConversation() {
    const messagesContainer = document.getElementById('chat-messages');
    if (!messagesContainer) return;
    
    const messages = Array.from(messagesContainer.querySelectorAll('.message')).map(msg => {
      const isUser = msg.classList.contains('user');
      const content = msg.querySelector('.message-content')?.innerHTML || '';
      return { type: isUser ? 'user' : 'ai', content: content };
    });
    
    localStorage.setItem('chat_conversation', JSON.stringify(messages));
    console.log('🧠 Conversation saved to localStorage', messages.length, 'messages');
  }

  // Load existing conversation from localStorage
  loadExistingConversation() {
    const savedConversation = localStorage.getItem('chat_conversation');
    if (!savedConversation) return;
    
    try {
      const messages = JSON.parse(savedConversation);
      console.log('🧠 Loading saved conversation:', messages.length, 'messages');
      
      // Clear existing welcome message if present
      const messagesContainer = document.getElementById('chat-messages');
      if (messagesContainer && messages.length > 0) {
        messagesContainer.innerHTML = '';
        
        // Restore messages
        messages.forEach(msg => {
          this.addMessageFromStorage(msg.content, msg.type);
        });
        
        this.scrollToBottom();
      }
    } catch (error) {
      console.error('🧠 Error loading conversation:', error);
      localStorage.removeItem('chat_conversation'); // Clear corrupted data
    }
  }

  // Add message from storage (without saving back to storage)
  addMessageFromStorage(message, sender) {
    const chatMessages = document.getElementById('chat-messages');
    if (!chatMessages) return;
    
    const messageDiv = document.createElement('div');
    messageDiv.className = `message ${sender}`;
    
    const avatar = document.createElement('div');
    avatar.className = 'message-avatar';
    avatar.textContent = sender === 'user' ? '👤' : '🧠';
    
    const content = document.createElement('div');
    content.className = 'message-content';
    content.innerHTML = message; // Use innerHTML since we saved it that way
    
    if (sender === 'user') {
      messageDiv.appendChild(content);
      messageDiv.appendChild(avatar);
    } else {
      messageDiv.appendChild(avatar);
      messageDiv.appendChild(content);
    }
    
    chatMessages.appendChild(messageDiv);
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