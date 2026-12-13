class ApplicationController < ActionController::Base
  protect_from_forgery with: :exception

  include Pundit::Authorization
  include Pagy::Method

  if Rails.env.production?
    rescue_from Exception do |ex|
      Rollbar.error(ex)
      Rails.logger.fatal(ex)

      respond_to do |format|
        format.html { render 'errors/error', layout: false, status: :internal_server_error }
        format.all  { head :internal_server_error }
      end
    end
  end

  rescue_from ActionController::RoutingError, with: :render_not_found
  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
  rescue_from ActionController::UnknownFormat, with: :render_not_acceptable

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized
  rescue_from Pundit::AuthorizationNotPerformedError, with: :user_not_authorized

  helper_method :logged_in?
  helper_method :current_user
  helper_method :current_service

  before_action :set_locale
  before_action :accept_terms, if: :logged_in?

  def render_not_found
    respond_to do |format|
      format.html { render template: 'errors/not_found', layout: false, status: :not_found }
      format.all { head :not_found }
    end
  end

  def render_not_acceptable
    respond_to do |format|
      format.html { render template: 'errors/not_acceptable', layout: false, status: :not_acceptable }
      format.all { head :not_acceptable }
    end
  end

  protected

  def current_user
    if session.key?(:member_id)
      @current_member ||= Member.find(session[:member_id])
    end
  rescue ActiveRecord::RecordNotFound
    session[:member_id] = nil
  end

  def current_service
    if session.key?(:service_id)
      @current_service ||= Service.find_by(member_id: session[:member_id],
                                           id: session[:service_id])
    end
  rescue ActiveRecord::RecordNotFound
    session[:service_id] = nil
  end

  def current_user?
    !!current_user
  end

  def logged_in?
    current_user?
  end

  def accept_terms
    store_path
    redirect_to terms_and_conditions_path if current_user.accepted_toc_at.blank?
  end

  def authenticate_member!
    if current_user
      finish_registration
    else
      redirect_to redirect_path
    end
  end

  def store_path
    session[:previous_request_url] = request.url
  end

  def previous_path
    session[:previous_request_url]
  end

  def finish_registration
    if current_user.requires_additional_details? && !providing_additional_details?
      redirect_to edit_member_details_path
    end
  end

  def providing_additional_details?
    [edit_member_path, edit_member_details_path].include? request.path
  end

  def logout!
    member = current_user
    MemberActivityRecorder.record(actor: member, key: 'member.logout') if member
    @current_member = nil
    reset_session
  end

  helper_method :redirect_path
  def redirect_path
    '/auth/codebar'
  end

  def authenticate_admin!
    deny_access unless logged_in? && current_user.is_admin?
  end

  def authenticate_admin_or_organiser!
    deny_access unless manager?
  end

  # An XHR must not follow the redirect to the HTML homepage: the browser
  # lands on a 200 page and rails-ujs reports it as a successful action.
  def deny_access
    return head(logged_in? ? :forbidden : :unauthorized) if request.xhr?

    redirect_to root_path, notice: "You can't be here"
  end

  def manager?
    logged_in? && current_user.manager?
  end

  helper_method :manager?
  helper_method :admin_namespace?

  def require_login
    unless logged_in?
      flash[:notice] = t('notifications.not_logged_in')
      redirect_to root_path
    end
  end

  def require_access
    require_login
  end

  def admin_namespace?
    controller_path.start_with?('admin/', 'super_admin/')
  end

  private

  def set_locale
    store_locale_to_cookie(params[:locale]) if locale
    I18n.locale = locale_value
  end

  def locale_value
    return I18n.default_locale if cookies[:locale].blank?
    return I18n.default_locale unless I18n.available_locales.include?(cookies[:locale].to_sym)

    cookies[:locale]
  end

  def user_not_authorized
    return head :forbidden if request.xhr?

    redirect_to(user_path, notice: 'You are not authorized to perform this action.')
  end

  def user_path
    request.referer || root_path
  end

  def chapters
    @chapters ||= Chapter.all
  end

  def redirect_back(fallback_location:, **args)
    referer = request.headers['Referer']
    if referer
      redirect_to referer, **args
    else
      redirect_to fallback_location, **args
    end
  end

  def store_locale_to_cookie(locale)
    cookies[:locale] = { value: locale,
                         expires: Time.zone.now + 36_000 }
  end

  def locale
    params[:locale] if params[:locale] && I18n.available_locales.include?(params[:locale].to_sym)
  end
end
