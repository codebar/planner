class Admin::EventsController < Admin::ApplicationController
  before_action :set_event, only: [:show]
  before_action :find_event, only: %i[edit update]

  def new
    @event = Event.new
  end

  def create
    @event = Event.new(event_params)
    return if render_organiser_selection_error('new')

    if save_with_organisers(@event)
      redirect_to [:admin, @event], notice: 'Event successfully created.'
    else
      flash[:notice] = 'Make sure you fill in all mandatory fields!'
      render 'new'
    end
  end

  def edit; end

  def show
    authorize @original_event

    @address = AddressPresenter.new(@event.venue.address) if @event.venue.present?
    @attending_students = InvitationPresenter.decorate_collection(@original_event.attending_students)
    @attending_coaches = InvitationPresenter.decorate_collection(@original_event.attending_coaches)

    render plain: @event.attendees_csv if request.format.csv?
  end

  def update
    @event.assign_attributes(event_params)
    return if render_organiser_selection_error('edit')

    if save_with_organisers(@event)
      redirect_to [:admin, @event], notice: 'You have just updated the event'
    else
      render 'edit', notice: 'Error'
    end
  end

  def invite
    @event = Event.find_by(slug: params[:event_id])
    authorize @event
    unless @event.invitable?
      return redirect_to admin_event_path(@event), flash: { warning: t('admin.event.not_invitable') }
    end

    @event.chapters.each do |chapter|
      InvitationManager.new.send_event_emails(@event, chapter, current_user.id)
    end

    redirect_to admin_event_path(@event), notice: 'Invitations will be emailed out soon.'
  end

  def attendees_emails
    event = Event.find_by(slug: params[:event_id])

    students = event.student_emails.join(', ')
    coaches = event.coach_emails.join(', ')

    @list = "STUDENTS\n\n#{students}\n\nCOACHES\n\n#{coaches}"

    return render plain: @list if request.format.text?

    redirect_to admin_event_path(event)
  end

  private

  def set_event
    @original_event = Event.find_by!(slug: params[:id])
    @event = EventPresenter.new(@original_event)
  end

  def event_params
    params.expect(event: [
                    :virtual, :name, :slug, :date_and_time, :local_date, :local_time, :local_end_time, :description,
                    :info, :schedule, :venue_id, :external_url, :coach_spaces, :student_spaces, :email, :announce_only,
                    :tito_url, :invitable, :time_zone, :student_questionnaire,
                    :confirmation_required, :surveys_required,
                    :audience, :coach_questionnaire, :show_faq, :display_coaches, :display_students,
                    { bronze_sponsor_ids: [] },
                    { silver_sponsor_ids: [] },
                    { gold_sponsor_ids: [] },
                    { sponsor_ids: [] },
                    { chapter_ids: [] }
                  ])
  end

  def organiser_ids
    params[:event][:organisers]
  end

  def save_with_organisers(record)
    saved = false
    Event.transaction do
      saved = record.save
      assign_organisers if saved
    end
    saved
  end

  def assign_organisers
    OrganiserAssigner.new(@event, organiser_ids).call
  end

  def render_organiser_selection_error(template)
    error = OrganiserAssigner.validation_error(@event, organiser_ids)
    return false unless error

    @event.errors.add(:base, error)
    flash.now[:warning] = @event.errors.full_messages
    render template, status: :unprocessable_content
    true
  end

  def find_event
    @event = Event.find_by(slug: params[:id])
  end
end
