module Api
  module V1
    class ShareLinksController < ApplicationController
      skip_before_action :authenticate_user!, only: [:show, :dashboard]
      before_action :find_share_link, only: [:show, :dashboard, :destroy]
      
      # GET /api/v1/share_links/:id
      # Public endpoint - shows shared dashboard data
      def show
        if @share_link.expired?
          render json: {
            success: false,
            error: 'This shared link has expired',
            expired: true
          }, status: :gone
          return
        end
        
        render json: {
          success: true,
          data: @share_link.dashboard_data,
          expires_at: @share_link.expires_at.iso8601,
          expires_in_hours: @share_link.expires_in_hours
        }
      end
      
      # GET /api/v1/share_links/:id/dashboard
      # Public endpoint - renders shared dashboard HTML
      def dashboard
        if @share_link.expired?
          render 'shared/share_link_expired', layout: 'public_share'
          return
        end
        
        @dashboard_data = @share_link.dashboard_data
        render 'shared/shared_dashboard', layout: 'public_share'
      end
      
      # POST /api/v1/share_links
      # Create a new share link
      def create
        period = params[:period] || 'last_28'
        platform = params[:platform]
        expires_in = parse_expires_in(params[:expires_in])
        
        begin
          Rails.logger.info "[Share Link] Creating share link for user #{current_user.id}, period: #{period}, platform: #{platform}, expires_in: #{expires_in}"
          
          @share_link = ShareLink.create_for_dashboard(
            current_user, 
            period: period, 
            platform: platform,
            expires_in: expires_in
          )
          
          Rails.logger.info "[Share Link] Share link created successfully with token: #{@share_link.token}"
          
          share_url = request.base_url + "/api/v1/share_links/#{@share_link.token}/dashboard"
          Rails.logger.info "[Share Link] Share URL generated: #{share_url}"
          
          render json: {
            success: true,
            share_link: {
              id: @share_link.id,
              token: @share_link.token,
              url: share_url,
              expires_at: @share_link.expires_at.iso8601,
              expires_in_hours: @share_link.expires_in_hours,
              period: period,
              platform: platform
            },
            message: "Share link created successfully! Valid for #{@share_link.expires_in_hours} hours."
          }
          
        rescue => e
          Rails.logger.error "[Share Link] Error creating share link: #{e.message}"
          render json: {
            success: false,
            error: "Failed to create share link: #{e.message}"
          }, status: :internal_server_error
        end
      end
      
      # DELETE /api/v1/share_links/:id
      # Revoke a share link
      def destroy
        if @share_link.user != current_user
          render json: {
            success: false,
            error: 'You can only delete your own share links'
          }, status: :forbidden
          return
        end
        
        @share_link.destroy
        
        render json: {
          success: true,
          message: 'Share link has been revoked'
        }
      end
      
      private
      
      def find_share_link
        token = params[:id] || params[:token]
        @share_link = ShareLink.find_by(token: token)
        
        unless @share_link
          render json: {
            success: false,
            error: 'Share link not found'
          }, status: :not_found
        end
      end
      
      def parse_expires_in(expires_in_param)
        case expires_in_param&.to_s&.downcase
        when '1h', '1hour', '1_hour'
          1.hour
        when '4h', '4hours', '4_hours'
          4.hours
        when '12h', '12hours', '12_hours'
          12.hours
        when '1d', '1day', '24h', '24hours'
          24.hours
        when '3d', '3days', '72h'
          72.hours
        when '1w', '1week', '7d', '7days'
          7.days
        else
          24.hours # Default to 24 hours
        end
      end
    end
  end
end
