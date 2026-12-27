class Admin::MeetingsController < Admin::ApplicationController
  before_action :set_meeting, except: %i[new create]

  def new
    @meeting = Meeting.new
  end

  def create
    @meeting = Meeting.new(meeting_attributes)
    return if render_organiser_selection_error('new')

    if persist_meeting(default_organisers: true)
      redirect_to [:admin, @meeting], notice: t('admin.messages.meeting.created')
    else
      flash[:notice] = @meeting.errors.full_messages.join(', ')
      render :new
    end
  end

  def show
    @invitations = @meeting.invitations.accepted.includes(:member).order(:created_at)

    render plain: @meeting.attendees_csv if request.format.csv?
  end

  def edit; end

  def update
    return if render_organiser_selection_error('edit')

    if persist_meeting
      redirect_to [:admin, @meeting], notice: t('admin.messages.meeting.updated')
    else
      flash[:notice] = @meeting.errors.full_messages.join(', ')
      render 'edit'
    end
  end

  def attendees_emails
    meeting = MeetingPresenter.new(@meeting)
    return render plain: meeting.attendees_emails if request.format.text?

    redirect_to admin_meeting_path(@meeting)
  end

  def invite
    InvitationManager.new.send_meeting_emails(@meeting)

    redirect_to admin_meeting_path(@meeting), notice: t('admin.messages.meeting.sending_invitations')
  end

  private

  def set_meeting
    @meeting = Meeting.find_by!(slug:)
  end

  def slug
    params.permit(:id)[:id]
  end

  def meeting_params
    params.expect(meeting: [
                    :name, :description, :slug, :date_and_time, :local_date, :local_time, :local_end_time,
                    :invitable, :spaces, :venue_id, :sponsor_id,
                    { chapters: [] }
                  ])
  end

  def meeting_attributes
    attributes = meeting_params
    return attributes unless attributes.key?(:chapters)

    attributes.merge(chapters: Chapter.where(id: submitted_chapter_ids).to_a)
  end

  def chapter_ids
    return if params[:meeting].blank?

    meeting_params[:chapters]
  end

  def submitted_chapter_ids
    Array(chapter_ids).reject(&:blank?)
  end

  def organiser_ids
    params[:meeting][:organisers]
  end

  def persist_meeting(default_organisers: false)
    saved = false
    Meeting.transaction do
      @meeting.assign_attributes(meeting_attributes)
      saved = @meeting.save
      assign_organisers(default_organisers:) if saved
    end
    saved
  end

  def assign_organisers(default_organisers: false)
    default_ids = default_organisers ? @meeting.default_organisers.pluck(:id) : nil
    OrganiserAssigner.new(@meeting, organiser_ids, default_ids:).call
  end

  def submitted_eligible_organisers
    return @meeting.eligible_organisers if chapter_ids.nil?

    @meeting.eligible_organisers_for(Chapter.where(id: submitted_chapter_ids))
  end

  def render_organiser_selection_error(template)
    error = OrganiserAssigner.validation_error(@meeting, organiser_ids, eligible: submitted_eligible_organisers)
    return false unless error

    @meeting.errors.add(:base, error)
    flash.now[:warning] = @meeting.errors.full_messages
    render template, status: :unprocessable_content
    true
  end
end
