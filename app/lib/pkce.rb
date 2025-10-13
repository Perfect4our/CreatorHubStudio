# frozen_string_literal: true

require "base64"
require "digest"

# PKCE helper for RFC 7636 Proof Key for Code Exchange
module PKCE
  module_function

  def verifier(length: 64)
    SecureRandom.urlsafe_base64(length)[0...length]
  end

  def challenge(verifier)
    Base64.urlsafe_encode64(Digest::SHA256.digest(verifier)).delete("=")
  end
end
