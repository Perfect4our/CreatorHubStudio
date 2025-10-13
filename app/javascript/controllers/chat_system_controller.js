import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["chatWindow", "toggleButton", "messages", "input", "profileSelect", "memoryCount", "coachContent", "videoUrlInput", "manualVideoTitle", "manualVideoDescription", "predictionResult", "notificationBadge", "scrollButton", "featureTitle", "featureDescription", "featurePriority", "bugTitle", "bugDescription", "bugExpected", "bugScreenshot", "generalSubject", "generalMessage", "modalOverlay", "predictModal", "compareModal", "analyticsModal", "trendingModal", "predictVideoUrl", "predictTargetAudience", "predictTimeframe", "predictGoal", "compareType", "compareMetric", "videoSelectionList", "analyticsDateRange", "analyticsType", "analyticsFocus", "trendingNiche", "trendingRegion", "contentType", "trendingAnalysis", "refreshInsightsBtn", "coachingPeriod", "coachingInsights", "fileInput", "attachmentButton", "imagePreviewContainer", "imagePreview", "imageFilename", "imageAnalyzing"]
  
  connect() {
    console.log('💬 Chat system controller connected');
    window.__paintProbeLog && window.__paintProbeLog.push({ at: `${performance.now().toFixed(1)}ms`, event: "stimulus-connect", ctrl: "chat_system", theme: document.documentElement.getAttribute("data-theme") });
    this.initializeChatSystem();
  }

  initializeChatSystem() {
    // Wait for theme to be applied before showing chat UI
    const checkTheme = () => {
      const theme = document.documentElement.getAttribute('data-theme');
      if (!theme) {
        // Theme not applied yet, wait a bit
        requestAnimationFrame(checkTheme);
        return;
      }
      
      // Mark chat as ready for display
      this.element.setAttribute("data-chat-ready", "true");
      this.element.setAttribute("data-chat-initialized", "true");
      
      // Initialize state
      this.isOpen = false;
      this.hasNotified = false;
      this.currentProfileId = null;
      this.activeTab = 'chat';
      this.selectedImage = null;
      this.imageAnalysis = null;
      this.quickActionsExpanded = true;
      
      // Ensure chat window starts hidden with proper CSS
      this.hideChatWindow();
      
      // Initialize components
      this.loadChatProfiles();
      this.initScrolling();
      this.setupClickOutside();
      this.loadExistingConversation();
      
      console.log('💬 Chat system initialized successfully');
    };
    
    // Start the check
    checkTheme();
  }

  hideChatWindow() {
    if (this.hasChatWindowTarget) {
      this.chatWindowTarget.classList.remove('open');
      this.chatWindowTarget.classList.add('hidden');
      // Force CSS properties to ensure proper hiding
      this.chatWindowTarget.style.display = 'none';
      this.chatWindowTarget.style.opacity = '0';
      this.chatWindowTarget.style.visibility = 'hidden';
      this.chatWindowTarget.style.pointerEvents = 'none';
    }
  }

  showChatWindow() {
    if (this.hasChatWindowTarget) {
      this.chatWindowTarget.classList.remove('hidden');
      this.chatWindowTarget.classList.add('open');
      // Force CSS properties to ensure proper showing
      this.chatWindowTarget.style.display = 'flex';
      this.chatWindowTarget.style.opacity = '1';
      this.chatWindowTarget.style.visibility = 'visible';
      this.chatWindowTarget.style.pointerEvents = 'auto';
    }
  }

  disconnect() {
    // Clean up listeners if controller is ever removed from the DOM
  }

  // Note: Using Stimulus data-action attributes for clean event handling

  // ------------------------------------------------------------
  // UI: Open / Close
  // ------------------------------------------------------------
  toggleChat() {
    console.log('💬 toggleChat called, current isOpen:', this.isOpen);
    this.isOpen = !this.isOpen;
    console.log('💬 toggling to isOpen:', this.isOpen);

    if (this.isOpen) {
      this.showChatWindow();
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
    const feedbackTab = document.getElementById('feedback-tab');
    
    if (chatTab && coachingTab && feedbackTab) {
      chatTab.classList.toggle('active', tabName === 'chat');
      coachingTab.classList.toggle('active', tabName === 'coaching');
      feedbackTab.classList.toggle('active', tabName === 'feedback');
      console.log('🔄 Tab buttons updated:', {
        chatActive: chatTab.classList.contains('active'),
        coachingActive: coachingTab.classList.contains('active'),
        feedbackActive: feedbackTab.classList.contains('active')
      });
    }
    
    // Update tab content
    const chatContent = document.getElementById('chat-content');
    const coachingContent = document.getElementById('coaching-content');
    const feedbackContent = document.getElementById('feedback-content');
    
    if (chatContent && coachingContent && feedbackContent) {
      chatContent.classList.toggle('active', tabName === 'chat');
      coachingContent.classList.toggle('active', tabName === 'coaching');
      feedbackContent.classList.toggle('active', tabName === 'feedback');
      console.log('🔄 Tab content updated:', {
        chatContentActive: chatContent.classList.contains('active'),
        coachingContentActive: coachingContent.classList.contains('active'),
        feedbackContentActive: feedbackContent.classList.contains('active')
      });
      
      // Initialize coaching when switching to coaching tab
      if (tabName === 'coaching') {
        setTimeout(() => this.loadCoachingInsights(), 100);
      }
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
    
    // Maximum height equivalent to 6-7 lines (line-height * 6.5)
    const maxHeight = 120;
    const minHeight = 40;
    
    const newHeight = Math.max(minHeight, Math.min(textarea.scrollHeight, maxHeight));
    textarea.style.height = newHeight + 'px';
    
    // Show scrollbar when content exceeds max height
    if (textarea.scrollHeight > maxHeight) {
      textarea.style.overflowY = 'auto';
    } else {
      textarea.style.overflowY = 'hidden';
    }
  }
  
  sendMessage() {
    const input = document.getElementById('chat-input');
    const message = input.value.trim();
    if (!message && !this.selectedImage) return;
    
    // Build message content with image context
    let displayMessage = message;
    let fullMessage = message;
    
    if (this.selectedImage && this.imageAnalysis) {
      fullMessage = `${message}\n\n**[Image Context]**: ${this.imageAnalysis}`;
    }
    
    // Add message to chat (with image preview if available)
    this.addMessageWithImage(displayMessage, 'user', this.selectedImage);
    
    input.value = '';
    this.autoResize({ target: input });
    this.showTypingIndicator();
    
    // Prepare request data
    const requestData = {
      message: fullMessage,
      strategy_profile_id: this.currentProfileId
    };
    
    if (this.selectedImage && this.imageAnalysis) {
      requestData.has_image = true;
      requestData.image_analysis = this.imageAnalysis;
    }
    
    fetch('/chat', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content
      },
      body: JSON.stringify(requestData)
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
      
      // Clear image after sending
      this.removeImage();
      
      setTimeout(() => document.getElementById('chat-input')?.focus(), 100);
    })
    .catch(error => {
      this.hideTypingIndicator();
      console.error('Chat API error:', error);
      this.addMessage('❌ **Connection Error:** Unable to connect right now. Please try again.', 'ai');
      setTimeout(() => document.getElementById('chat-input')?.focus(), 100);
    });
  }
  
  // Enhanced addMessage to handle image previews in chat
  addMessageWithImage(message, sender, imageFile = null) {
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

    // Add image preview for user messages
    if (sender === 'user' && imageFile) {
      const imageContainer = document.createElement('div');
      imageContainer.className = 'message-image-container';
      imageContainer.style.cssText = 'margin-bottom: 8px;';

      const img = document.createElement('img');
      img.style.cssText = 'max-width: 200px; max-height: 150px; border-radius: 8px; border: 1px solid #e5e7eb; object-fit: cover;';
      
      const reader = new FileReader();
      reader.onload = (e) => {
        img.src = e.target.result;
      };
      reader.readAsDataURL(imageFile);

      imageContainer.appendChild(img);
      content.appendChild(imageContainer);
    }

    // Add text content
    if (message) {
      const textContent = document.createElement('div');
      if (sender === 'user') {
        textContent.textContent = message;
      } else {
        textContent.innerHTML = this.formatMarkdown(message);
      }
      content.appendChild(textContent);
    }

    // Assemble message
    messageDiv.appendChild(avatar);
    messageDiv.appendChild(content);
    chatMessages.appendChild(messageDiv);
    this.scrollToBottomSmooth();

    // Save conversation after adding message
    this.saveConversation();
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
    // Initialize state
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
    
    messageDiv.appendChild(avatar);
    messageDiv.appendChild(content);
    
    chatMessages.appendChild(messageDiv);
  }

  // Close chat helper
  closeChat() {
    console.log('💬 Closing chat');
    this.isOpen = false;
    this.hideChatWindow();
    this.saveConversation(); // Save when closing
    console.log('💬 Chat closed and conversation saved');
  }

  // Clear conversation (only on logout/refresh)
  clearConversation() {
    localStorage.removeItem('chat_conversation');
    console.log('🧠 Conversation cleared from storage');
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

  // ------------------------------------------------------------
  // Feedback Tab Functionality
  // ------------------------------------------------------------

  // Switch between feedback form types
  switchFeedbackType(event) {
    const feedbackType = event.currentTarget.dataset.feedbackType;
    console.log('📝 Switching to feedback type:', feedbackType);
    
    // Update feedback type buttons
    const buttons = document.querySelectorAll('.feedback-type-btn');
    buttons.forEach(btn => {
      btn.classList.toggle('active', btn.dataset.feedbackType === feedbackType);
    });
    
    // Show corresponding form
    const forms = document.querySelectorAll('.feedback-form');
    forms.forEach(form => {
      const formId = `${feedbackType}-feedback-form`;
      form.classList.toggle('active', form.id === formId);
    });
  }

  // Star rating functionality
  setRating(event) {
    const rating = parseInt(event.currentTarget.dataset.rating);
    const stars = document.querySelectorAll('.star-btn');
    const ratingText = document.getElementById('rating-text');
    
    stars.forEach((star, index) => {
      star.classList.toggle('selected', index < rating);
      star.style.opacity = index < rating ? '1' : '0.3';
    });
    
    this.selectedRating = rating;
    
    const ratingLabels = {
      1: 'Poor - Major improvements needed',
      2: 'Fair - Some issues to address', 
      3: 'Good - Meets expectations',
      4: 'Great - Exceeds expectations',
      5: 'Excellent - Outstanding experience'
    };
    
    if (ratingText) {
      ratingText.textContent = `${rating} star${rating > 1 ? 's' : ''} - ${ratingLabels[rating]}`;
    }
  }

  // Submit feature request
  async submitFeatureRequest() {
    try {
      const title = this.featureTitleTarget.value.trim();
      const description = this.featureDescriptionTarget.value.trim();
      const priority = this.featurePriorityTarget.value;
      
      if (!title || !description) {
        this.showFeedbackError('Please fill in all required fields');
        return;
      }
      
      const response = await fetch('/feedback', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: JSON.stringify({
          type: 'feature_request',
          title: title,
          description: description,
          priority: priority
        })
      });
      
      if (response.ok) {
        this.showFeedbackSuccess('🚀 Feature request submitted successfully! We\'ll review it within 48 hours.');
        this.clearFeatureForm();
      } else {
        throw new Error('Failed to submit feature request');
      }
    } catch (error) {
      console.error('Feature request error:', error);
      this.showFeedbackError('Failed to submit feature request. Please try again.');
    }
  }

  // Submit bug report
  async submitBugReport() {
    try {
      const title = this.bugTitleTarget.value.trim();
      const description = this.bugDescriptionTarget.value.trim();
      const expected = this.bugExpectedTarget.value.trim();
      
      if (!title || !description || !expected) {
        this.showFeedbackError('Please fill in all required fields');
        return;
      }
      
      const formData = new FormData();
      formData.append('type', 'bug_report');
      formData.append('title', title);
      formData.append('description', description);
      formData.append('expected', expected);
      
      if (this.bugScreenshotTarget.files[0]) {
        formData.append('screenshot', this.bugScreenshotTarget.files[0]);
      }
      
      const response = await fetch('/feedback', {
        method: 'POST',
        headers: {
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: formData
      });
      
      if (response.ok) {
        this.showFeedbackSuccess('🐛 Bug report submitted successfully! Our team will investigate this issue.');
        this.clearBugForm();
      } else {
        throw new Error('Failed to submit bug report');
      }
    } catch (error) {
      console.error('Bug report error:', error);
      this.showFeedbackError('Failed to submit bug report. Please try again.');
    }
  }

  // Submit general feedback
  async submitGeneralFeedback() {
    try {
      const subject = this.generalSubjectTarget.value.trim();
      const message = this.generalMessageTarget.value.trim();
      
      if (!subject || !message) {
        this.showFeedbackError('Please fill in all required fields');
        return;
      }
      
      const response = await fetch('/feedback', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: JSON.stringify({
          type: 'general_feedback',
          subject: subject,
          message: message,
          rating: this.selectedRating || null
        })
      });
      
      if (response.ok) {
        this.showFeedbackSuccess('💌 Feedback submitted successfully! Thank you for helping us improve.');
        this.clearGeneralForm();
      } else {
        throw new Error('Failed to submit feedback');
      }
    } catch (error) {
      console.error('General feedback error:', error);
      this.showFeedbackError('Failed to submit feedback. Please try again.');
    }
  }

  // Toggle FAQ items
  toggleFaq(event) {
    const faqId = event.currentTarget.dataset.faq;
    const answer = document.getElementById(`faq-${faqId}`);
    const toggle = event.currentTarget.querySelector('.faq-toggle');
    
    if (answer && toggle) {
      const isOpen = answer.style.display === 'block';
      answer.style.display = isOpen ? 'none' : 'block';
      toggle.textContent = isOpen ? '+' : '−';
    }
  }

  // Show feedback success message
  showFeedbackSuccess(message) {
    // Remove any existing feedback messages
    const existingMessages = document.querySelectorAll('.feedback-message');
    existingMessages.forEach(msg => msg.remove());
    
    const messageDiv = document.createElement('div');
    messageDiv.className = 'feedback-message success';
    messageDiv.textContent = message;
    
    const feedbackMessages = document.getElementById('feedback-messages');
    if (feedbackMessages) {
      feedbackMessages.appendChild(messageDiv);
    } else {
      // Fallback: insert at the top of feedback content
      const feedbackContent = document.querySelector('.feedback-content');
      feedbackContent.insertBefore(messageDiv, feedbackContent.firstChild);
    }
    
    // Auto-remove after 5 seconds
    setTimeout(() => {
      messageDiv.remove();
    }, 5000);
  }

  // Show feedback error message
  showFeedbackError(message) {
    // Remove any existing feedback messages
    const existingMessages = document.querySelectorAll('.feedback-message');
    existingMessages.forEach(msg => msg.remove());
    
    const messageDiv = document.createElement('div');
    messageDiv.className = 'feedback-message error';
    messageDiv.textContent = message;
    
    const feedbackMessages = document.getElementById('feedback-messages');
    if (feedbackMessages) {
      feedbackMessages.appendChild(messageDiv);
    } else {
      // Fallback: insert at the top of feedback content
      const feedbackContent = document.querySelector('.feedback-content');
      feedbackContent.insertBefore(messageDiv, feedbackContent.firstChild);
    }
    
    // Auto-remove after 5 seconds
    setTimeout(() => {
      messageDiv.remove();
    }, 5000);
  }

  // Clear form methods
  clearFeatureForm() {
    this.featureTitleTarget.value = '';
    this.featureDescriptionTarget.value = '';
    this.featurePriorityTarget.value = 'medium';
  }

  clearBugForm() {
    this.bugTitleTarget.value = '';
    this.bugDescriptionTarget.value = '';
    this.bugExpectedTarget.value = '';
    this.bugScreenshotTarget.value = '';
  }

  clearGeneralForm() {
    this.generalSubjectTarget.value = '';
    this.generalMessageTarget.value = '';
    this.selectedRating = null;
    
    // Reset star rating
    const stars = document.querySelectorAll('.star-btn');
    const ratingText = document.getElementById('rating-text');
    stars.forEach(star => {
      star.classList.remove('selected');
      star.style.opacity = '0.3';
    });
    if (ratingText) {
      ratingText.textContent = 'Click stars to rate';
    }
  }

  // ------------------------------------------------------------
  // Modal System Functionality
  // ------------------------------------------------------------

  // Open specific modals
  predictVideo() {
    this.openModal('predict-video-modal');
  }

  compareVideos() {
    this.openModal('compare-videos-modal');
    this.loadVideosList();
  }

  getAnalytics() {
    this.openModal('analytics-modal');
  }

  getTrending() {
    this.openModal('trending-modal');
  }

  // Generic modal open/close
  openModal(modalId) {
    const overlay = this.modalOverlayTarget;
    const modal = document.getElementById(modalId);
    
    if (overlay && modal) {
      overlay.style.display = 'flex';
      modal.style.display = 'block';
      
      // Add active class for animations
      setTimeout(() => {
        overlay.classList.add('active');
        modal.classList.add('active');
      }, 10);
      
      // Prevent body scroll - scoped to modal overlay only
      // NOTE: Removed global document.body manipulation to prevent interference with theme/header
      // document.body.style.overflow = 'hidden';
    }
  }

  closeModal(event) {
    // Prevent closing if clicking inside modal content
    if (event && event.target.closest('.chat-modal-content')) {
      return;
    }
    
    const overlay = this.modalOverlayTarget;
    
    if (overlay) {
      overlay.classList.remove('active');
      
      // Wait for animation before hiding
      setTimeout(() => {
        overlay.style.display = 'none';
        
        // Hide all modals
        const modals = overlay.querySelectorAll('.chat-modal');
        modals.forEach(modal => {
          modal.style.display = 'none';
          modal.classList.remove('active');
        });
        
        // Restore body scroll - scoped cleanup
        // NOTE: Removed global document.body manipulation to prevent interference with theme/header
        // document.body.style.overflow = '';
      }, 200);
    }
  }

  // Load videos list for comparison modal
  async loadVideosList() {
    try {
      const response = await fetch('/api/user_videos', {
        headers: {
          'X-CSRF-Token': this.getCsrfToken()
        }
      });
      
      if (response.ok) {
        const data = await response.json();
        this.populateVideosList(data.videos);
      }
    } catch (error) {
      console.error('Failed to load videos list:', error);
    }
  }

  populateVideosList(videos) {
    const container = this.videoSelectionListTarget;
    container.innerHTML = '';
    
    if (videos && videos.length > 0) {
      videos.forEach(video => {
        const videoItem = document.createElement('label');
        videoItem.className = 'video-selection-item';
        videoItem.innerHTML = `
          <input type="checkbox" value="${video.id}" data-chat-system-target="selectedVideo">
          <div class="video-info">
            <div class="video-title">${video.title}</div>
            <div class="video-stats">${video.view_count} views • ${video.published_at}</div>
          </div>
        `;
        container.appendChild(videoItem);
      });
    } else {
      container.innerHTML = '<div class="no-videos">No videos found. Connect your YouTube channel to see your videos.</div>';
    }
  }

  // Handle compare type change
  handleCompareTypeChange(event) {
    const customSelection = document.getElementById('custom-video-selection');
    if (event.target.value === 'custom') {
      customSelection.style.display = 'block';
      this.loadVideosList();
    } else {
      customSelection.style.display = 'none';
    }
  }

  // Submit modal forms
  async submitPredictVideo() {
    try {
      const videoUrl = this.predictVideoUrlTarget.value.trim();
      const targetAudience = this.predictTargetAudienceTarget.value;
      const timeframe = this.predictTimeframeTarget.value;
      const goals = Array.from(this.predictGoalTargets)
        .filter(checkbox => checkbox.checked)
        .map(checkbox => checkbox.value);

      if (!videoUrl) {
        this.showModalError('Please enter a video URL or title');
        return;
      }

      const response = await fetch('/chat/predict_video', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: JSON.stringify({
          video_data: {
            url: videoUrl,
            target_audience: targetAudience,
            timeframe: timeframe,
            goals: goals
          }
        })
      });

      if (response.ok) {
        const data = await response.json();
        this.closeModal();
        this.addMessage(data.prediction, 'ai');
        this.clearPredictForm();
      } else {
        throw new Error('Failed to generate prediction');
      }
    } catch (error) {
      console.error('Predict video error:', error);
      this.showModalError('Failed to generate prediction. Please try again.');
    }
  }

  async submitCompareVideos() {
    try {
      const comparisonType = this.compareTypeTargets.find(radio => radio.checked)?.value;
      const metrics = Array.from(this.compareMetricTargets)
        .filter(checkbox => checkbox.checked)
        .map(checkbox => checkbox.value);
      
      let videoIds = [];
      if (comparisonType === 'custom') {
        videoIds = Array.from(document.querySelectorAll('[data-chat-system-target="selectedVideo"]:checked'))
          .map(checkbox => checkbox.value);
      }

      if (metrics.length === 0) {
        this.showModalError('Please select at least one metric to compare');
        return;
      }

      const response = await fetch('/chat/compare_videos', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: JSON.stringify({
          comparison_type: comparisonType,
          metrics: metrics,
          video_ids: videoIds
        })
      });

      if (response.ok) {
        const data = await response.json();
        this.closeModal();
        this.addMessage(data.analysis, 'ai');
        this.clearCompareForm();
      } else {
        throw new Error('Failed to generate comparison');
      }
    } catch (error) {
      console.error('Compare videos error:', error);
      this.showModalError('Failed to generate comparison. Please try again.');
    }
  }

  async submitAnalytics() {
    try {
      const dateRange = this.analyticsDateRangeTarget.value;
      const analysisTypes = Array.from(this.analyticsTypeTargets)
        .filter(checkbox => checkbox.checked)
        .map(checkbox => checkbox.value);
      const focus = this.analyticsFocusTarget.value;

      if (analysisTypes.length === 0) {
        this.showModalError('Please select at least one analysis type');
        return;
      }

      const response = await fetch('/chat/analytics', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: JSON.stringify({
          date_range: dateRange,
          analysis_types: analysisTypes,
          focus: focus
        })
      });

      if (response.ok) {
        const data = await response.json();
        this.closeModal();
        this.addMessage(data.insights, 'ai');
        this.clearAnalyticsForm();
      } else {
        throw new Error('Failed to generate analytics');
      }
    } catch (error) {
      console.error('Analytics error:', error);
      this.showModalError('Failed to generate analytics. Please try again.');
    }
  }

  async submitTrending() {
    try {
      const niche = this.trendingNicheTarget.value.trim();
      const region = this.trendingRegionTarget.value;
      const contentType = this.contentTypeTargets.find(radio => radio.checked)?.value;
      const analysisTypes = Array.from(this.trendingAnalysisTargets)
        .filter(checkbox => checkbox.checked)
        .map(checkbox => checkbox.value);

      const response = await fetch('/chat/trending', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: JSON.stringify({
          niche: niche,
          region: region,
          content_type: contentType,
          analysis_types: analysisTypes
        })
      });

      if (response.ok) {
        const data = await response.json();
        this.closeModal();
        this.addMessage(data.trending_insights, 'ai');
        this.clearTrendingForm();
      } else {
        throw new Error('Failed to generate trending analysis');
      }
    } catch (error) {
      console.error('Trending analysis error:', error);
      this.showModalError('Failed to generate trending analysis. Please try again.');
    }
  }

  // Modal error display
  showModalError(message) {
    // Find the active modal
    const activeModal = document.querySelector('.chat-modal.active');
    if (!activeModal) return;

    // Remove existing error messages
    const existingErrors = activeModal.querySelectorAll('.modal-error');
    existingErrors.forEach(error => error.remove());

    // Create error message
    const errorDiv = document.createElement('div');
    errorDiv.className = 'modal-error';
    errorDiv.innerHTML = `
      <div class="modal-error-content">
        <span class="modal-error-icon">⚠️</span>
        <span class="modal-error-text">${message}</span>
      </div>
    `;

    // Insert before modal footer
    const modalFooter = activeModal.querySelector('.chat-modal-footer');
    modalFooter.parentNode.insertBefore(errorDiv, modalFooter);

    // Auto-remove after 5 seconds
    setTimeout(() => {
      errorDiv.remove();
    }, 5000);
  }

  // Clear form methods
  clearPredictForm() {
    this.predictVideoUrlTarget.value = '';
    this.predictTargetAudienceTarget.value = 'auto';
    this.predictTimeframeTarget.value = 'immediate';
    this.predictGoalTargets.forEach(checkbox => checkbox.checked = false);
  }

  clearCompareForm() {
    this.compareTypeTargets.forEach(radio => radio.checked = radio.value === 'recent');
    this.compareMetricTargets.forEach(checkbox => {
      checkbox.checked = checkbox.value === 'views' || checkbox.value === 'engagement';
    });
    document.getElementById('custom-video-selection').style.display = 'none';
  }

  clearAnalyticsForm() {
    this.analyticsDateRangeTarget.value = '28';
    this.analyticsTypeTargets.forEach(checkbox => {
      checkbox.checked = checkbox.value === 'growth' || checkbox.value === 'audience';
    });
    this.analyticsFocusTarget.value = 'overall';
  }

  clearTrendingForm() {
    this.trendingNicheTarget.value = '';
    this.trendingRegionTarget.value = 'global';
    this.contentTypeTargets.forEach(radio => radio.checked = radio.value === 'all');
    this.trendingAnalysisTargets.forEach(checkbox => {
      checkbox.checked = checkbox.value === 'keywords' || checkbox.value === 'timing';
    });
  }

  // ------------------------------------------------------------
  // Coaching Tab Functionality  
  // ------------------------------------------------------------

  // Initialize coaching tab when first accessed
  initializeCoaching() {
    // Check if coaching tab is active
    const coachingTab = document.getElementById('coaching-tab');
    if (coachingTab && coachingTab.classList.contains('active')) {
      this.loadCoachingInsights();
    }
  }

  // Load coaching insights
  async loadCoachingInsights() {
    try {
      this.showCoachingLoading();
      
      const period = this.coachingPeriodTarget.value || '28';
      
      const response = await fetch('/chat/coaching_notifications', {
        method: 'GET',
        headers: {
          'X-CSRF-Token': this.getCsrfToken()
        }
      });

      if (response.ok) {
        const data = await response.json();
        this.displayCoachingInsights(data.insights);
        this.hideCoachingLoading();
      } else {
        throw new Error('Failed to load coaching insights');
      }
    } catch (error) {
      console.error('Coaching insights error:', error);
      this.showCoachingError('Unable to load coaching insights. Please try again.');
    }
  }

  // Refresh coaching insights
  async refreshCoachingInsights() {
    try {
      // First trigger analytics refresh to get new data
      const refreshResponse = await fetch('/chat/refresh_analytics', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        }
      });
      
      const refreshData = await refreshResponse.json();
      
      if (refreshData.success) {
        // Show refresh notification for analytics
        this.showCoachingRefreshNotification('Analytics refresh started! Loading updated insights...');
        
        // Wait a moment for the job to start, then reload insights
        setTimeout(() => {
          this.loadCoachingInsights();
        }, 2000);
      } else {
        // If analytics refresh fails, still try to reload existing insights
        console.warn('Analytics refresh failed:', refreshData.message);
        this.loadCoachingInsights();
        this.showCoachingRefreshNotification();
      }
    } catch (error) {
      console.error('Analytics refresh error:', error);
      // Fallback to just reloading insights
      this.loadCoachingInsights();
      this.showCoachingRefreshNotification();
    }
  }
  
  // Show coaching refresh notification
  showCoachingRefreshNotification(message = 'Data has been refreshed') {
    // Remove any existing notifications
    const existingNotifications = document.querySelectorAll('.coaching-refresh-notification');
    existingNotifications.forEach(notification => notification.remove());
    
    // Create new notification
    const notification = document.createElement('div');
    notification.className = 'coaching-refresh-notification';
    notification.textContent = message;
    
    // Add to body
    document.body.appendChild(notification);
    
    // Auto-remove after 5 seconds (longer for analytics messages)
    setTimeout(() => {
      notification.remove();
    }, 5000);
  }

  // Handle period change
  changePeriod() {
    this.loadCoachingInsights();
  }

  // Retry loading insights
  retryCoachingInsights() {
    this.loadCoachingInsights();
  }

  // Display coaching insights
  displayCoachingInsights(insightsText) {
    const container = document.getElementById('coaching-insights-content');
    if (!container) return;

    // Parse insights and create structured display
    container.innerHTML = this.formatCoachingInsights(insightsText);
    container.style.display = 'block';
    
    // Hide other states
    this.hideCoachingLoading();
    this.hideCoachingError();
    this.hideCoachingEmpty();
  }

  // Format coaching insights with structured display
  formatCoachingInsights(insightsText) {
    // Create structured insight cards
    const insights = this.parseInsightsText(insightsText);
    
    return `
      <div class="coaching-insights-list">
        ${insights.map(insight => `
          <div class="coaching-insight-card ${insight.type}">
            <div class="insight-header">
              <div class="insight-icon">${insight.icon}</div>
              <div class="insight-title">${insight.title}</div>
              <div class="insight-priority ${insight.priority}">${insight.priority}</div>
            </div>
            <div class="insight-content">
              ${insight.content}
            </div>
            ${insight.actions ? `
              <div class="insight-actions">
                ${insight.actions.map(action => `
                  <button class="insight-action-btn" data-action="click->chat-system#executeInsightAction" data-insight-action="${action.type}">
                    ${action.label}
                  </button>
                `).join('')}
              </div>
            ` : ''}
          </div>
        `).join('')}
      </div>
      
      <div class="coaching-summary">
        <div class="summary-header">
          <div class="summary-icon">📋</div>
          <div class="summary-title">Quick Summary</div>
        </div>
        <div class="summary-content">
          <div class="summary-stats">
            <div class="summary-stat">
              <div class="stat-number">${insights.length}</div>
              <div class="stat-label">Insights Found</div>
            </div>
            <div class="summary-stat">
              <div class="stat-number">${insights.filter(i => i.priority === 'high').length}</div>
              <div class="stat-label">High Priority</div>
            </div>
            <div class="summary-stat">
              <div class="stat-number">${insights.filter(i => i.actions && i.actions.length > 0).length}</div>
              <div class="stat-label">Actionable</div>
            </div>
          </div>
        </div>
      </div>
    `;
  }

  // Parse insights text into structured data
  parseInsightsText(text) {
    // This is a simplified parser - in production you'd want more sophisticated parsing
    const insights = [];
    
    // Split by sections and analyze
    const sections = text.split(/(?=\d+\.|📈|📊|🎯|⚠️|💡)/);
    
    sections.forEach((section, index) => {
      if (section.trim()) {
        const insight = this.parseInsightSection(section.trim(), index);
        if (insight) insights.push(insight);
      }
    });
    
    // If no structured parsing worked, create a general insight
    if (insights.length === 0) {
      insights.push({
        type: 'general',
        icon: '🔔',
        title: 'Performance Analysis',
        content: text,
        priority: 'medium',
        actions: [
          { type: 'discuss', label: '💬 Discuss in Chat' }
        ]
      });
    }
    
    return insights;
  }

  // Parse individual insight section
  parseInsightSection(section, index) {
    let type = 'general';
    let icon = '💡';
    let priority = 'medium';
    
    // Determine type and icon based on content
    if (section.includes('growth') || section.includes('Growth')) {
      type = 'growth';
      icon = '📈';
      priority = 'high';
    } else if (section.includes('engagement') || section.includes('Engagement')) {
      type = 'engagement'; 
      icon = '💬';
      priority = 'high';
    } else if (section.includes('content') || section.includes('Content')) {
      type = 'content';
      icon = '🎯';
    } else if (section.includes('optimization') || section.includes('Optimization')) {
      type = 'optimization';
      icon = '⚡';
    } else if (section.includes('warning') || section.includes('concern')) {
      type = 'warning';
      icon = '⚠️';
      priority = 'high';
    }
    
    // Extract title (first line or sentence)
    const lines = section.split('\n');
    const title = lines[0].replace(/^\d+\.\s*/, '').replace(/^[📈📊🎯⚠️💡]\s*/, '').trim();
    
    // Content is the rest
    const content = lines.slice(1).join('\n').trim() || section;
    
    return {
      type,
      icon,
      title: title || `Insight ${index + 1}`,
      content,
      priority,
      actions: [
        { type: 'discuss', label: '💬 Discuss' },
        { type: 'learn-more', label: '📚 Learn More' }
      ]
    };
  }

  // Execute insight actions
  executeInsightAction(event) {
    const actionType = event.currentTarget.dataset.insightAction;
    const insightCard = event.currentTarget.closest('.coaching-insight-card');
    const insightTitle = insightCard.querySelector('.insight-title').textContent;
    
    switch (actionType) {
      case 'discuss':
        // Switch to chat tab and start conversation about this insight
        this.switchTab({ currentTarget: { dataset: { tab: 'chat' } } });
        setTimeout(() => {
          const input = document.getElementById('chat-input');
          if (input) {
            input.value = `I'd like to discuss this insight: "${insightTitle}". Can you provide more details?`;
            input.focus();
          }
        }, 100);
        break;
      case 'learn-more':
        // Open modal or provide more information
        this.openInsightModal(insightTitle);
        break;
    }
  }

  // Quick coaching action methods
  async getContentStrategy() {
    await this.sendCoachingQuery('Can you provide specific content strategy recommendations based on my recent performance?');
  }

  async getGrowthTips() {
    await this.sendCoachingQuery('What are the best growth strategies for my channel based on my current metrics?');
  }

  async getEngagementHelp() {
    await this.sendCoachingQuery('How can I improve audience engagement and interaction with my content?');
  }

  async getOptimization() {
    await this.sendCoachingQuery('What optimization opportunities do you see in my channel performance?');
  }

  // Send coaching query to chat
  async sendCoachingQuery(query) {
    // Switch to chat tab
    this.switchTab({ currentTarget: { dataset: { tab: 'chat' } } });
    
    // Wait a moment for tab switch
    setTimeout(() => {
      const input = document.getElementById('chat-input');
      if (input) {
        input.value = query;
        // Trigger send message
        this.sendMessage();
      }
    }, 100);
  }

  // Connect YouTube channel
  connectYouTube() {
    // Redirect to YouTube connection page
    window.location.href = '/oauth/youtube';
  }

  // Show/hide coaching states
  showCoachingLoading() {
    document.getElementById('coaching-loading').style.display = 'block';
    this.hideCoachingError();
    this.hideCoachingEmpty();
    document.getElementById('coaching-insights-content').style.display = 'none';
  }

  hideCoachingLoading() {
    document.getElementById('coaching-loading').style.display = 'none';
  }

  showCoachingError(message) {
    const errorState = document.getElementById('coaching-error-state');
    const errorText = document.getElementById('coaching-error-text');
    
    if (errorText) errorText.textContent = message;
    if (errorState) errorState.style.display = 'block';
    
    this.hideCoachingLoading();
    this.hideCoachingEmpty();
    document.getElementById('coaching-insights-content').style.display = 'none';
  }

  hideCoachingError() {
    document.getElementById('coaching-error-state').style.display = 'none';
  }

  showCoachingEmpty() {
    document.getElementById('coaching-empty-state').style.display = 'block';
    this.hideCoachingLoading();
    this.hideCoachingError();
    document.getElementById('coaching-insights-content').style.display = 'none';
  }

  hideCoachingEmpty() {
    document.getElementById('coaching-empty-state').style.display = 'none';
  }

  // Cost optimization monitoring
  async showCostOptimizationStats() {
    try {
      const response = await fetch('/api/usage_stats?days=7', {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': this.getCsrfToken()
        }
      })

      const data = await response.json()
      
      if (response.ok) {
        this.displayCostOptimizationStats(data)
      } else {
        console.error('Failed to load cost optimization stats:', data.error)
      }
    } catch (error) {
      console.error('Cost optimization stats error:', error)
    }
  }

  displayCostOptimizationStats(data) {
    const { usage_stats, cost_optimization } = data
    
    // Create modal content for cost optimization stats
    const modalContent = `
      <div class="cost-optimization-stats">
        <h3 class="text-lg font-semibold mb-4">💰 Cost Optimization Stats (Last 7 Days)</h3>
        
        <div class="stats-grid mb-6">
          <div class="stat-card">
            <div class="stat-value">$${usage_stats.total_cost}</div>
            <div class="stat-label">Total API Cost</div>
          </div>
          <div class="stat-card">
            <div class="stat-value">${usage_stats.total_tokens.toLocaleString()}</div>
            <div class="stat-label">Total Tokens</div>
          </div>
          <div class="stat-card">
            <div class="stat-value">${cost_optimization.cache_hit_rate}%</div>
            <div class="stat-label">Cache Hit Rate</div>
          </div>
          <div class="stat-card">
            <div class="stat-value">${cost_optimization.token_savings}%</div>
            <div class="stat-label">Token Savings</div>
          </div>
        </div>

        <div class="usage-by-type mb-4">
          <h4 class="font-semibold mb-2">Usage by Type:</h4>
          ${Object.entries(usage_stats.usage_by_type).map(([type, stats]) => `
            <div class="type-stats">
              <span class="type-name">${type}:</span>
              <span class="type-details">${stats.count} requests, ${stats.tokens} tokens, $${stats.cost.toFixed(4)}</span>
            </div>
          `).join('')}
        </div>

        ${usage_stats.cache_stats ? `
          <div class="cache-performance">
            <h4 class="font-semibold mb-2">🔄 Cache Performance:</h4>
            <div class="cache-details">
              <p>Cache Entries: ${usage_stats.cache_stats.total_entries}</p>
              <p>Cache Hits: ${usage_stats.cache_stats.total_hits}</p>
              <p>Cost Saved: $${usage_stats.cache_stats.total_cost_saved.toFixed(4)}</p>
              <p>Efficiency: ${usage_stats.cache_stats.cache_efficiency}%</p>
            </div>
          </div>
        ` : ''}
      </div>
    `

    // Show modal with stats
    this.showStatsModal('Cost Optimization Stats', modalContent)
  }

  showStatsModal(title, content) {
    // Create a simple modal overlay
    const modalOverlay = document.createElement('div')
    modalOverlay.className = 'fixed inset-0 bg-black bg-opacity-50 flex items-center justify-center z-50'
    modalOverlay.innerHTML = `
      <div class="bg-white dark:bg-gray-800 rounded-lg p-6 max-w-2xl max-h-96 overflow-y-auto">
        <div class="flex justify-between items-center mb-4">
          <h2 class="text-xl font-bold text-gray-900 dark:text-white">${title}</h2>
          <button class="text-gray-500 hover:text-gray-700 dark:text-gray-400 dark:hover:text-gray-200" onclick="this.closest('.fixed').remove()">
            <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12"></path>
            </svg>
          </button>
        </div>
        <div class="text-gray-900 dark:text-white">${content}</div>
      </div>
    `
    
    document.body.appendChild(modalOverlay)
  }

  // Helper to get CSRF token
  getCsrfToken() {
    return document.querySelector('meta[name="csrf-token"]').content;
  }

  // ===============================================
  // IMAGE ATTACHMENT FUNCTIONALITY
  // ===============================================

  selectImage() {
    if (this.hasFileInputTarget) {
      this.fileInputTarget.click()
    }
  }

  handleImageSelected(event) {
    const file = event.target.files[0]
    if (!file) return

    // Validate file type
    if (!file.type.startsWith('image/')) {
      alert('Please select an image file.')
      return
    }

    // Validate file size (max 10MB)
    if (file.size > 10 * 1024 * 1024) {
      alert('Image size must be less than 10MB.')
      return
    }

    this.selectedImage = file
    this.showImagePreview(file)
    this.analyzeImage(file)
  }

  showImagePreview(file) {
    const reader = new FileReader()
    reader.onload = (e) => {
      if (this.hasImagePreviewTarget) {
        this.imagePreviewTarget.src = e.target.result
      }
      if (this.hasImageFilenameTarget) {
        this.imageFilenameTarget.textContent = file.name
      }
      if (this.hasImagePreviewContainerTarget) {
        this.imagePreviewContainerTarget.style.display = 'block'
      }
    }
    reader.readAsDataURL(file)
  }

  removeImage() {
    this.selectedImage = null
    this.imageAnalysis = null
    
    if (this.hasImagePreviewContainerTarget) {
      this.imagePreviewContainerTarget.style.display = 'none'
    }
    if (this.hasFileInputTarget) {
      this.fileInputTarget.value = ''
    }
    if (this.hasImageAnalyzingTarget) {
      this.imageAnalyzingTarget.style.display = 'none'
    }
  }

  async analyzeImage(file) {
    if (!file || !this.hasImageAnalyzingTarget) return

    this.imageAnalyzingTarget.style.display = 'block'

    try {
      const formData = new FormData()
      formData.append('image', file)

      const response = await fetch('/chat/analyze_image', {
        method: 'POST',
        headers: {
          'X-CSRF-Token': this.getCsrfToken()
        },
        body: formData
      })

      const data = await response.json()
      
      if (data.success) {
        this.imageAnalysis = data.analysis
        this.imageAnalyzingTarget.style.display = 'none'
        console.log('📸 Image analyzed:', this.imageAnalysis)
      } else {
        console.error('Image analysis failed:', data.error)
        this.imageAnalyzingTarget.textContent = '⚠️ Analysis failed'
      }
    } catch (error) {
      console.error('Image analysis error:', error)
      this.imageAnalyzingTarget.textContent = '⚠️ Analysis failed'
    }
  }
}
