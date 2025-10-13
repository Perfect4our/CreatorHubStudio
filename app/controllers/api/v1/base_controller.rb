# API V1 Base Controller - Common functionality for all API v1 controllers
# Provides authentication, JSON formatting, and error handling
module Api
  module V1
    class BaseController < ApplicationController
      before_action :authenticate_user!
      protect_from_forgery with: :null_session

      rescue_from ActiveRecord::RecordNotFound do
        render json: { error: "not_found" }, status: :not_found
      end

      rescue_from ActiveRecord::RecordInvalid do |exception|
        render json: { 
          error: "validation_failed", 
          details: exception.record.errors.full_messages 
        }, status: :unprocessable_entity
      end

      rescue_from ActionController::ParameterMissing do |exception|
        render json: { 
          error: "missing_parameter", 
          parameter: exception.param 
        }, status: :bad_request
      end

      private

      def render_success(data = {}, status = :ok)
        render json: data, status: status
      end

      def render_error(message, status = :bad_request, details = {})
        render json: { error: message }.merge(details), status: status
      end
    end
  end
end
