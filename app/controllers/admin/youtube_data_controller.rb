module Admin
  class YoutubeDataController < ApplicationController
    before_action :authenticate_user!
    before_action :ensure_admin!

    def fetch
      user = User.find_by(id: params[:user_id])
      unless user
        render json: { error: 'User not found' }, status: :not_found and return
      end

      YoutubeTokenRefresherService.refresh!(user)
      metrics = YoutubeAnalyticsFetcherService.new(user).fetch_views(start_date: Date.yesterday, end_date: Date.yesterday)
      render json: { success: true, fetched: metrics.size }
    end

    private

    def ensure_admin!
      head :forbidden unless current_user&.admin?
    end
  end
end 