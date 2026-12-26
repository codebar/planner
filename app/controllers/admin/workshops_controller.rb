class Admin::WorkshopsController < Admin::ApplicationController
  include Admin::WorkshopConcerns

  before_action :set_workshop_by_id, only: %i[show edit destroy update]
  before_action :set_and_decorate_workshop, only: %i[attendees_checklist attendees_emails send_invites changes]
  before_action :set_workshop, only: %i[sponsor destroy_sponsor host destroy_host]
  before_action :set_sponsor, only: %i[sponsor host]

  def index
    @chapter = Chapter.find(chapter_id)
    authorize @chapter
    @pagy, @workshops = pagy(@chapter.workshops.includes(:sponsors))
    @accepted_counts = WorkshopInvitation.accepted.where(workshop: @workshops).group(:workshop_id).count
  end

  def new
    chapter_id = params[:chapter_id].presence
    @workshop = if chapter_id && Chapter.exists?(chapter_id)
      Workshop.new(chapter_id:)
    else
      Workshop.new
    end
    authorize @workshop
  end

  def create
    resolve_chapter_name_to_id
    @workshop = Workshop.new(workshop_params)
    @workshop.selected_host_id = host_id
    @workshop.created_by = current_user
    authorize(@workshop)
    return if render_organiser_selection_error('new')
    return finish_creation if @workshop.save

    flash[:warning] = @workshop.errors.full_messages; render 'new'
  end

  def edit
    authorize @workshop
  end

  def show
    authorize @workshop
    @workshop = WorkshopPresenter.decorate(@workshop)
    if request.format.csv?
      csv_to_render = params[:type].eql?('labels') ? @workshop.attendees_csv : @workshop.pairing_csv
      return render plain: csv_to_render
    end

    set_admin_workshop_data
    @cancellation_summary = Workshops::CancellationSummary.for(@workshop) if @workshop.cancellable?
    working_groups_service = WorkingGroups::Service.for(@workshop)
    @working_groups_board = working_groups_service.board if working_groups_service.visible?
  end

  def update
    authorize @workshop

    @workshop.assign_attributes(workshop_params.merge(selected_host_id: host_id))
    return if params[:workshop].key?(:organisers) && render_organiser_selection_error('edit')

    return render_update_error unless @workshop.valid?

    @workshop.save
    update_workshop_details
    redirect_to admin_workshop_path(@workshop), notice: I18n.t('admin.messages.workshop.updated')
  end

  def send_invites; end

  def attendees_checklist
    return render plain: @workshop.attendees_checklist if request.format.text?

    redirect_to admin_workshop_path(@workshop),
                notice: I18n.t('messages.invalid_format', invalid_format: request.format)
  end

  def attendees_emails
    return render plain: @workshop.attendees_emails if request.format.text?

    redirect_to admin_workshop_path(@workshop)
  end

  def invite
    set_workshop
    authorize @workshop
    warning = invite_block_warning
    return redirect_to admin_workshop_path(@workshop), flash: { warning: } if warning

    audience = params[:for]
    send_workshop_invitations(audience)

    redirect_to admin_workshop_path(@workshop), notice: "Invitations to #{audience} are being emailed out."
  end

  def rsvp
    @workshop = Workshop.find(params[:workshop_id])
    authorize @workshop, :update?

    @eligible_count = @workshop.invitations
                               .joins(:member)
                               .merge(Member.not_banned)
                               .count

    return if params[:q].blank?

    @pagy, @invitations = paginate_matching_invitations(params[:q])
  end

  def destroy
    authorize(@workshop)

    if @workshop.deletable?
      @workshop.destroy

      redirect_to admin_root_path, notice: t('admin.workshop.destroy.success')
    else
      redirect_to admin_workshop_path(@workshop), notice: t('admin.workshop.destroy.failure')
    end
  end

  def changes
    invitations = @workshop.invitations
                           .where.not(attending: nil)
                           .includes(:member).order('members.name')

    @coach_invitations = invitations.to_coaches
    @student_invitations = invitations.to_students
  end

  def sponsor
    flash[:notice] = if workshop_sponsors.save
      'Sponsor added successfully'
    else
      workshop_sponsors.errors.full_messages.to_s
    end
    redirect_back fallback_location: root_path
  end

  def destroy_sponsor
    @sponsor = Sponsor.find(params[:sponsor_id])
    @workshop.workshop_sponsors.find_by(sponsor: @sponsor).destroy
    redirect_back fallback_location: root_path
  end

  def host
    set_sponsor
    @workshop_sponsor = WorkshopSponsor.find_or_create_by(workshop: @workshop, sponsor: @sponsor)
    @workshop_sponsor.update(host: true)
    flash[:notice] = 'Host set successfully'

    redirect_back fallback_location: root_path
  end

  def destroy_host
    @workshop.workshop_sponsors.find_by(host: true).update(host: false)

    redirect_back fallback_location: root_path
  end

  private

  def invite_block_warning
    return t('admin.workshop.cancelled_cannot_invite') if @workshop.cancelled?
    return t('admin.workshop.not_invitable') unless @workshop.invitable?

    nil
  end

  def send_workshop_invitations(audience)
    if @workshop.virtual?
      InvitationManager.new.send_virtual_workshop_emails(@workshop, audience, current_user.id)
    else
      InvitationManager.new.send_workshop_emails(@workshop, audience, current_user.id)
    end
  end

  def resolve_chapter_name_to_id
    chapter_value = params.dig(:workshop, :chapter_id)
    return if chapter_value.blank? || chapter_value.match?(/\A\d+\z/)

    chapter = Chapter.find_by('LOWER(name) = LOWER(?)', chapter_value.strip)
    params[:workshop][:chapter_id] = chapter&.id
  end

  def paginate_matching_invitations(query)
    eligible = @workshop.invitations
                        .joins(:member)
                        .merge(Member.not_banned)
    invitations = eligible.merge(Member.find_members_by_name(query))
                          .includes(:member)
                          .order('members.name, members.surname')
    pagy(invitations)
  end

  def workshop_params
    params.expect(workshop: [
                    :local_date, :local_time, :local_end_time, :chapter_id,
                    :invitable, :seats, :virtual, :slack_channel, :slack_channel_link,
                    :rsvp_open_local_date, :rsvp_open_local_time, :description,
                    :rsvp_close_local_date, :rsvp_close_local_time,
                    :coach_spaces, :student_spaces,
                    { sponsor_ids: [] }
                  ])
  end

  def chapter_id
    params.permit(:chapter_id)[:chapter_id]
  end

  def set_workshop_by_id
    @workshop = Workshop.find(params[:id])
  end

  def set_and_decorate_workshop
    workshop = Workshop.find(params[:workshop_id])
    @workshop = WorkshopPresenter.decorate(workshop)
  end

  def workshop_id
    params.permit(:workshop_id)[:workshop_id]
  end

  def assign_host(host_id)
    return unless host_id

    host = @workshop.workshop_sponsors.find_or_initialize_by(sponsor_id: host_id)
    return if @workshop.host.eql?(host.sponsor)

    @workshop.workshop_sponsors.where(sponsor: @workshop.host).destroy_all
    host.update(host: true)
  end

  def assign_organisers(organiser_ids)
    OrganiserAssigner.new(@workshop, organiser_ids).call
  end

  def finish_creation
    MemberActivityRecorder.record(actor: current_user, key: 'workshop.created',
                                  trackable: @workshop)
    assign_organisers_or_default
    assign_host(host_id)
    redirect_to admin_workshop_path(@workshop), notice: I18n.t('admin.messages.workshop.created')
  end

  def assign_organisers_or_default
    OrganiserAssigner.new(@workshop, organiser_ids, default_ids: default_organiser_ids).call
  end

  def default_organiser_ids
    @workshop.default_organisers.pluck(:id)
  end

  def host_id
    params.expect(workshop: [:host])[:host]
  end

  def organiser_ids
    params[:workshop][:organisers]
  end

  def update_workshop_details
    assign_organisers(organiser_ids) if params[:workshop].key?(:organisers)
    assign_host(host_id)
  end

  def render_organiser_selection_error(template)
    error = OrganiserAssigner.validation_error(@workshop, organiser_ids)
    return false unless error

    render_with_organiser_error(template, error)
    true
  end

  def render_with_organiser_error(template, error)
    @workshop.errors.add(:base, error)
    flash.now[:warning] = @workshop.errors.full_messages
    render template, status: :unprocessable_content
  end

  def render_update_error
    flash[:warning] = @workshop.errors.full_messages
    render 'edit'
  end

  def set_sponsor
    @sponsor = Sponsor.find(params[:workshop][:sponsor_ids])
  end

  def workshop_sponsor(host = false)
    @workshop_sponsor ||= WorkshopSponsor.new(workshop: @workshop, sponsor: @sponsor, host:)
  end
end
