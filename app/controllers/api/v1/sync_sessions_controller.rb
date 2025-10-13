# SyncSessions API Controller - Manages post-OAuth sync state tracking
# Provides endpoints for creating and monitoring sync sessions
module Api
  module V1
    class SyncSessionsController < BaseController
      # POST /api/v1/sync_sessions
      # Creates a new sync session for the authenticated user
      # 
      # Parameters:
      #   - provider (optional): The OAuth provider (default: "google")
      #   - external_account_id (optional): The external account identifier
      #
      # Response:
      #   - 201: { id: session_id }
      #   - 422: Validation errors
      def create
        # Accept optional provider/external_account_id but default sensibly
        provider = params[:provider].presence || "google"
        external_id = params[:external_account_id].presence

        session = current_user.sync_sessions.create!(
          provider: provider,
          external_account_id: external_id,
          status: "queued",
          progress: 0,
          meta: {}
        )
        
        render_success({ id: session.id }, :created)
      end

      # GET /api/v1/sync_sessions/:id
      # Returns the current state of a sync session
      #
      # Response:
      #   - 200: { id, status, progress, error }
      #   - 404: Session not found or doesn't belong to current user
      def show
        session = current_user.sync_sessions.find(params[:id])
        
        render_success({
          id: session.id,
          status: session.status,
          progress: session.progress,
          error: session.error
        })
      end

      private

      def sync_session_params
        params.permit(:provider, :external_account_id)
      end
    end
  end
end
