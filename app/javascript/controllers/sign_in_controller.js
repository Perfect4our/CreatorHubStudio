import { Controller } from "@hotwired/stimulus"

// Handles SPA-style sign-in via fetch/XHR
export default class extends Controller {
  static targets = ["email", "password", "remember", "error"]

  connect() {
    // Intercept form submit
    this.element.addEventListener('submit', this.submit.bind(this))
  }

  submit(event) {
    event.preventDefault()
    this.clearError()

    const url = this.element.action
    const email = this.emailTarget.value.trim()
    const password = this.passwordTarget.value
    const remember = this.rememberTarget.checked
    const csrfToken = document.querySelector('meta[name="csrf-token"]').content

    fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'X-CSRF-Token': csrfToken
      },
      body: JSON.stringify({ user: { email, password, remember_me: remember } })
    })
    .then(response => {
      return response.json().then(json => {
        if (!response.ok) throw new Error(json.error || 'Login failed')
        return json
      })
    })
    .then(data => {
      if (data.success) {
        window.location.href = data.redirect
      } else {
        this.displayError(data.error || 'Invalid credentials')
      }
    })
    .catch(error => {
      this.displayError(error.message)
    })
  }

  displayError(message) {
    if (this.hasErrorTarget) {
      this.errorTarget.textContent = message
      this.errorTarget.classList.remove('d-none')
    } else {
      alert(message)
    }
  }

  clearError() {
    if (this.hasErrorTarget) {
      this.errorTarget.textContent = ''
      this.errorTarget.classList.add('d-none')
    }
  }
} 