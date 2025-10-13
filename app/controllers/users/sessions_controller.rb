class Users::SessionsController < Devise::SessionsController
  respond_to :html, :json

  def create
    # SPA login: parse JSON body if content-type is JSON
    if request.format.json?
      begin
        json_body = JSON.parse(request.body.read)
        # Expect user credentials under 'user' key
        params[:user] = json_body["user"] || json_body
      rescue JSON::ParserError
        return render json: { success: false, error: "Invalid JSON payload" }, status: :unprocessable_entity
      end
    end
    self.resource = warden.authenticate!(auth_options)
    set_flash_message!(:notice, :signed_in)
    sign_in(resource_name, resource)
    yield resource if block_given?
    respond_to do |format|
      format.html { redirect_to after_sign_in_path_for(resource) }
      format.json { render json: { success: true, redirect: after_sign_in_path_for(resource) } }
    end
  rescue ::StandardError => e
    respond_to do |format|
      format.html { super }
      format.json { render json: { success: false, error: "Invalid email or password." }, status: :unprocessable_entity }
    end
  end
end
