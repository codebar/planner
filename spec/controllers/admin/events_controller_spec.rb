require 'rails_helper'

RSpec.describe Admin::EventsController do
  let(:admin) { Fabricate(:member) }
  let(:event) { Fabricate(:event, chapters: [chapter]) }
  let(:chapter) { Fabricate(:chapter) }

  before do
    admin.add_role(:organiser, event)
    login(admin)
  end

  describe 'POST #invite' do
    it 'passes current_user.id to send_event_emails' do
      manager = instance_spy(InvitationManager)
      allow(InvitationManager).to receive(:new).and_return(manager)

      post :invite, params: { event_id: event.slug }

      expect(manager).to have_received(:send_event_emails).with(event, chapter, admin.id)
    end

    it 'redirects to the event page' do
      post :invite, params: { event_id: event.slug }

      expect(response).to redirect_to(admin_event_path(event))
    end

    it 'sets a notice' do
      post :invite, params: { event_id: event.slug }

      expect(flash[:notice]).to eq('Invitations will be emailed out soon.')
    end

    context 'when the event is not invitable' do
      before { event.update_column(:invitable, false) }

      it 'warns instead of claiming invitations are on their way, and enqueues nothing' do
        manager = instance_spy(InvitationManager)
        allow(InvitationManager).to receive(:new).and_return(manager)

        post :invite, params: { event_id: event.slug }

        expect(manager).not_to have_received(:send_event_emails)
        expect(response).to redirect_to(admin_event_path(event))
        expect(flash[:warning]).to eq('The event is not invitable')
        expect(flash[:notice]).to be_nil
      end
    end
  end

  describe 'POST #invite with unauthorised user' do
    it 'redirects unauthorised users' do
      unauthorised = Fabricate(:member)
      login(unauthorised)

      post :invite, params: { event_id: event.slug }

      expect(response).to redirect_to(root_path)
      expect(flash[:notice]).to eq('You can\'t be here')
    end
  end

  describe 'GET #new' do
    render_views

    it 'renders with native date and time inputs' do
      get :new

      expect(response.body).to include('type="date"')
      expect(response.body).to include('type="time"')
    end
  end

  describe 'GET #edit' do
    render_views

    it 'pre-fills date and time values in ISO format' do
      get :edit, params: { id: event.slug }

      expect(response.body).to include("value=\"#{event.date_and_time.strftime('%Y-%m-%d')}\"")
      expect(response.body).to include("value=\"#{event.time.strftime('%H:%M')}\"")
    end
  end

  describe 'organiser assignment' do
    let(:organiser) { Fabricate(:member) }
    let(:removed_organiser) { Fabricate(:member) }
    let(:event_attributes) do
      {
        name: event.name,
        slug: event.slug,
        description: event.description,
        info: event.info,
        schedule: event.schedule,
        local_date: event.date_and_time.strftime('%d/%m/%Y'),
        local_time: event.date_and_time.strftime('%H:%M'),
        local_end_time: event.ends_at.strftime('%H:%M'),
        coach_spaces: event.coach_spaces,
        student_spaces: event.student_spaces,
        virtual: '1',
        chapter_ids: [chapter.id]
      }
    end

    before { organiser.add_role(:organiser, chapter) }

    def create_event(overrides = {})
      post :create, params: { event: event_attributes.merge(overrides) }
    end

    def update_event(organisers: :omitted)
      submitted = organisers == :omitted ? {} : { organisers: }
      patch :update, params: { id: event.slug, event: event_attributes.merge(submitted) }
    end

    it 'grants organisers on create' do
      create_event(slug: 'new-event-slug', name: 'New event', organisers: [organiser.id.to_s])

      expect(Event.find_by(slug: 'new-event-slug').organisers).to contain_exactly(organiser)
    end

    it 'rejects an unknown id on create without creating an event' do
      create_event(slug: 'bad-event-slug', name: 'Bad event', organisers: ['999999999'])

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('Unknown organiser IDs: 999999999')
      expect(Event.find_by(slug: 'bad-event-slug')).to be_nil
    end

    it 'rejects a non-manager member on create without creating an event' do
      plain_member = Fabricate(:member)

      create_event(slug: 'bad-event-slug', name: 'Bad event', organisers: [plain_member.id.to_s])

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('Select valid organisers.')
      expect(Event.find_by(slug: 'bad-event-slug')).to be_nil
    end

    it 'creates an event without organisers when none are selected' do
      create_event(slug: 'new-event-slug', name: 'New event')

      expect(Event.find_by(slug: 'new-event-slug').organisers).to be_empty
    end

    it 'writes no permission with a nil resource id on create' do
      create_event(slug: 'new-event-slug', name: 'New event', organisers: [organiser.id.to_s])

      created = Event.find_by(slug: 'new-event-slug')
      expect(Permission.where(resource_type: 'Event', resource_id: created.id, name: 'organiser').count).to eq(1)
      expect(Permission.where(resource_type: 'Event', resource_id: nil, name: 'organiser')).to be_empty
    end

    it 'grants a new organiser on update' do
      update_event(organisers: [organiser.id.to_s])

      expect(response).to redirect_to(admin_event_path(event))
      expect(event.reload.organisers).to contain_exactly(organiser)
    end

    it 'revokes organisers left out of the submission' do
      admin.add_role(:organiser, event)
      removed_organiser.add_role(:organiser, chapter)

      update_event(organisers: [organiser.id.to_s])

      expect(event.reload.organisers).to contain_exactly(organiser)
    end

    it 'clears the roster when only the blank sentinel is submitted' do
      admin.add_role(:organiser, event)

      update_event(organisers: [''])

      expect(event.reload.organisers).to be_empty
    end

    it 'preserves the roster when the parameter is omitted' do
      admin.add_role(:organiser, event)

      update_event

      expect(event.reload.organisers).to include(admin)
    end

    it 'rejects an unknown organiser id without writing' do
      admin.add_role(:organiser, event)

      update_event(organisers: ['999999999'])

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('Unknown organiser IDs: 999999999')
      expect(event.reload.organisers).to contain_exactly(admin)
    end

    it 'rejects an organiser without a manager role without writing' do
      admin.add_role(:organiser, event)
      plain_member = Fabricate(:member)

      update_event(organisers: [plain_member.id.to_s])

      expect(response).to have_http_status(:unprocessable_content)
      expect(event.reload.organisers).to contain_exactly(admin)
    end
  end
end
