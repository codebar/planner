require 'rails_helper'

RSpec.describe Admin::WorkshopsController do
  let!(:workshop) { Fabricate(:workshop) }
  let(:admin) { Fabricate(:member) }

  before do
    login_as_organiser(admin, workshop.chapter)
  end

  def count_queries(&block)
    n = 0
    callback = ->(*) { n += 1 }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
    n
  end

  def assigns(symbol)
    controller.instance_variable_get("@#{symbol}")
  end

  describe 'POST #invite' do
    let(:manager) { instance_spy(InvitationManager) }

    before { allow(InvitationManager).to receive(:new).and_return(manager) }

    it 'enqueues the invitation emails and sets a notice' do
      post :invite, params: { workshop_id: workshop.id, for: 'students' }

      expect(manager).to have_received(:send_workshop_emails).with(workshop, 'students', admin.id)
      expect(response).to redirect_to(admin_workshop_path(workshop))
      expect(flash[:notice]).to eq('Invitations to students are being emailed out.')
    end

    it 'enqueues the virtual invitation emails for a virtual workshop' do
      virtual_workshop = Fabricate(:virtual_workshop, chapter: workshop.chapter)

      post :invite, params: { workshop_id: virtual_workshop.id, for: 'students' }

      expect(manager).to have_received(:send_virtual_workshop_emails).with(virtual_workshop, 'students', admin.id)
      expect(manager).not_to have_received(:send_workshop_emails)
    end

    context 'when the workshop is not invitable' do
      before { workshop.update_column(:invitable, false) }

      it 'warns instead of claiming invitations are on their way, and enqueues nothing' do
        post :invite, params: { workshop_id: workshop.id, for: 'students' }

        expect(manager).not_to have_received(:send_workshop_emails)
        expect(manager).not_to have_received(:send_virtual_workshop_emails)
        expect(response).to redirect_to(admin_workshop_path(workshop))
        expect(flash[:warning]).to eq('The workshop is not invitable')
        expect(flash[:notice]).to be_nil
      end
    end
  end

  describe 'GET #show' do
    it 'loads the workshop attendance page with attendees' do
      Fabricate(:workshop_invitation, workshop:, attending: true)
      get :show, params: { id: workshop.id }

      expect(response).to have_http_status(:success)
    end

    it 'loads the attendance page in a bounded number of queries, regardless of attendee count' do
      attendee = Fabricate(:member)
      4.times { Fabricate(:past_attending_workshop_invitation, member: attendee) }
      2.times { Fabricate(:attendance_warning, member: attendee) }
      Fabricate(:member_note, member: attendee, created_at: 1.day.ago)
      Fabricate(:workshop_invitation, workshop:, member: attendee, attending: true, role: 'Student')
      Fabricate(:workshop_invitation, workshop:, attending: true, role: 'Coach')

      # adds a second attendee to catch per-row scaling
      Fabricate(:workshop_invitation, workshop:, attending: true, role: 'Student')

      count = count_queries { get :show, params: { id: workshop.id } }

      expect(response).to have_http_status(:success)
      expect(count).to be < 50
    end

    context 'when rendering the page' do
      render_views

      it 'links to the RSVP members page instead of rendering an invitations select' do
        Fabricate(:workshop_invitation, workshop:, attending: nil)
        get :show, params: { id: workshop.id }

        expect(response.body).to include(admin_workshop_rsvp_path(workshop))
        expect(response.body).not_to include('chosen-select')
        expect(response.body).not_to include('outstanding invitations')
      end
    end
  end

  describe 'GET #index' do
    render_views

    it 'lists the chapter workshops with accepted attendance counts' do
      Fabricate(:workshop_invitation, workshop:, attending: true)
      Fabricate(:workshop_invitation, workshop:, attending: true)
      Fabricate(:workshop_invitation, workshop:, attending: false)

      get :index, params: { chapter_id: workshop.chapter.id }

      expect(response).to have_http_status(:success)
      expect(assigns(:accepted_counts)[workshop.id]).to eq(2)
    end

    it 'paginates workshops at 20 per page' do
      chapter = workshop.chapter
      55.times { Fabricate(:workshop_no_sponsor, chapter:) }

      get :index, params: { chapter_id: chapter.id }

      expect(assigns(:workshops).size).to eq(20)
      expect(assigns(:pagy).pages).to eq(3)
    end

    it 'computes accepted counts correctly past the first page' do
      chapter = workshop.chapter
      55.times do |i|
        workshop = Fabricate(:workshop_no_sponsor, chapter:, date_and_time: (i + 1).days.ago)
        Fabricate(:workshop_invitation, workshop:, attending: true)
      end

      get :index, params: { chapter_id: chapter.id, page: 2 }

      expect(assigns(:workshops).size).to eq(20)
      expect(assigns(:accepted_counts).values).to all(eq(1))
    end

    it 'renders an empty listing for an out-of-range page (global :empty_page overflow policy)' do
      chapter = workshop.chapter
      55.times { Fabricate(:workshop_no_sponsor, chapter:) }

      get :index, params: { chapter_id: chapter.id, page: 999 }

      expect(response).to have_http_status(:success)
      expect(assigns(:workshops).size).to eq(0)
    end

    it 'renders the listing in a bounded number of queries, regardless of workshop count' do
      chapter = workshop.chapter
      25.times do
        workshop = Fabricate(:workshop_no_sponsor, chapter:)
        Fabricate(:workshop_invitation, workshop:, attending: true)
      end

      count = count_queries { get :index, params: { chapter_id: chapter.id } }

      expect(response).to have_http_status(:success)
      expect(count).to be < 30
    end
  end

  describe 'GET #rsvp' do
    render_views

    let(:member) { Fabricate(:member, name: 'Zoe', surname: 'Searchable') }
    let!(:matching) { Fabricate(:workshop_invitation, workshop:, member:, attending: nil) }

    before do
      Fabricate(:ban, member: Fabricate(:member, name: 'Bob', surname: 'Banned'))
      Fabricate(:workshop_invitation, workshop:, attending: true) # an already-attending member (counts toward eligible)
      Fabricate(:workshop_invitation, member:) # an invite for a DIFFERENT workshop
    end

    it 'is not accessible without organiser rights' do
      allow(controller).to receive(:manager?).and_return(false)
      get :rsvp, params: { workshop_id: workshop.id }

      expect(response).to redirect_to(root_path)
    end

    it 'assigns the eligible count and no invitations when no search term is given' do
      get :rsvp, params: { workshop_id: workshop.id }

      expect(assigns(:eligible_count)).to eq(2) # matching + other; banned is excluded from the count
      expect(assigns(:invitations)).to be_nil
      expect(response).to have_http_status(:success)
    end

    it 'returns only matching invited members for the workshop, excluding banned members' do
      get :rsvp, params: { workshop_id: workshop.id, q: 'Zoe' }

      expect(assigns(:invitations).map(&:id)).to eq([matching.id])
    end

    it 'excludes banned members from search results' do
      get :rsvp, params: { workshop_id: workshop.id, q: 'Banned' }

      expect(assigns(:invitations)).to be_empty
      expect(response.body).to include('No members found')
    end

    it 'filters by member name case-insensitively across first and surname' do
      get :rsvp, params: { workshop_id: workshop.id, q: 'SEARCHA' }

      expect(assigns(:invitations).map(&:id)).to eq([matching.id])
    end

    it 'eager loads member so rendering does not query per row' do
      3.times { Fabricate(:workshop_invitation, workshop:, member: Fabricate(:member, name: 'Eager', surname: 'Load'), attending: nil) }

      get :rsvp, params: { workshop_id: workshop.id, q: 'Eager' }

      expect(assigns(:invitations).all? { |i| i.association(:member).loaded? }).to be(true)
    end

    it 'paginates results at 20 per page and preserves the search term across pages' do
      21.times do |i|
        Fabricate(:workshop_invitation, workshop:, member: Fabricate(:member, name: "Page#{i}", surname: 'User'), attending: nil)
      end

      get :rsvp, params: { workshop_id: workshop.id, q: 'Page' }

      expect(assigns(:pagy).pages).to eq(2)
      expect(assigns(:invitations).size).to eq(20)
      expect(response.body).to include('page=2')

      get :rsvp, params: { workshop_id: workshop.id, q: 'Page', page: 2 }

      expect(assigns(:invitations).size).to eq(1)
      expect(assigns(:invitations).first.member.name).to start_with('Page')
    end

    it 'renders the not-attending badge and RSVP toggle for a declined member' do
      declined = Fabricate(:member, name: 'Declined', surname: 'Member')
      Fabricate(:workshop_invitation, workshop:, member: declined, attending: false)

      get :rsvp, params: { workshop_id: workshop.id, q: 'Declined' }

      expect(response.body).to include('Not attending')
      expect(response.body).to include('RSVP')
      expect(response.body).not_to include('Mark as not attending')
    end

    it 'renders the eligible count, search box, back link and toggle forms' do
      get :rsvp, params: { workshop_id: workshop.id, q: 'Zoe' }

      expect(response.body).to include('invited members')
      expect(response.body).to include('Search')
      expect(response.body).to include('Back to')
      # q: 'Zoe' only returns `matching` (attending: nil) -> its button says 'RSVP'
      expect(response.body).to include('RSVP')
      expect(response.body).not_to include('Mark as not attending')
    end

    it 'renders the not-attending toggle for an already-attending result' do
      attending_member = Fabricate(:member, name: 'Aaron', surname: 'Other')
      Fabricate(:workshop_invitation, workshop:, member: attending_member, attending: true)

      get :rsvp, params: { workshop_id: workshop.id, q: 'Aaron' }

      expect(response.body).to include('Mark as not attending')
    end
  end

  describe 'POST #create' do
    let(:sponsor) { Fabricate(:sponsor) }

    it 'permits rsvp_close_local_date and rsvp_close_local_time' do
      expect do
        post :create, params: { workshop: { rsvp_close_local_date: '01/12/2020', rsvp_close_local_time: '15:00', host: '' } }
      end.not_to raise_error
    end

    it 'does not create a physical workshop without a host' do
      expect do
        post :create, params: { workshop: {
          chapter_id: workshop.chapter.id,
          local_date: (Time.zone.now + 1.week).strftime('%d/%m/%Y'),
          local_time: '15:00',
          local_end_time: '17:00',
          virtual: '0',
          host: ''
        } }
      end.not_to change(Workshop, :count)

      expect(flash[:warning]).to include("Host can't be blank")
    end

    it 'stamps created_by and records workshop.created' do
      post :create, params: { workshop: {
        chapter_id: workshop.chapter.id,
        local_date: (Time.zone.now + 1.week).strftime('%d/%m/%Y'),
        local_time: '15:00',
        local_end_time: '17:00',
        virtual: '1',
        slack_channel: '#test',
        slack_channel_link: 'https://slack.com/test',
        coach_spaces: 5,
        student_spaces: 15,
        host: nil
      } }

      created = Workshop.unscoped.order(:id).last
      expect(created.created_by).to eq(admin)
      expect(PublicActivity::Activity.exists?(owner: admin, key: 'workshop.created',
                                              trackable: created)).to be(true)
    end

    context 'when no chapter is selected' do
      render_views

      def create_workshop
        post :create, params: {
          workshop: {
            chapter_id: '', local_date: '2026-09-21', local_time: '18:00',
            local_end_time: '22:00', host: sponsor.id.to_s,
            sponsor_ids: ['', sponsor.id.to_s], description: '',
            rsvp_open_local_date: '', rsvp_open_local_time: '',
            rsvp_close_local_date: '2026-09-21', rsvp_close_local_time: '14:30',
            virtual: '0', coach_spaces: '0', student_spaces: '0', invitable: '1'
          }
        }
      end

      it 'renders the form with a validation warning instead of raising' do
        expect { create_workshop }.not_to raise_error
        expect(response).to have_http_status(:ok)
        expect(flash[:warning]).to include("Chapter can't be blank")
      end

      it 'keeps the submitted RSVP close values in the form' do
        create_workshop

        expect(response.body).to include('value="2026-09-21"')
        expect(response.body).to include('value="14:30"')
      end
    end
  end

  describe 'POST #create organiser assignment' do
    let(:organiser) { Fabricate(:member) }

    it 'does not raise when organiser_ids are provided' do
      organiser.add_role(:organiser, workshop.chapter)
      expect do
        post :create, params: {
          workshop: {
            chapter_id: workshop.chapter.id,
            local_date: (Time.zone.now + 1.week).strftime('%d/%m/%Y'),
            local_time: '15:00', local_end_time: '17:00',
            virtual: '1', slack_channel: 'workshop-channel',
            slack_channel_link: 'https://codebar.slack.link/workshop-channel',
            coach_spaces: 5, student_spaces: 15,
            host: nil, organisers: [organiser.id.to_s]
          }
        }
      end.not_to raise_error
      created = Workshop.unscoped.order(:id).last
      expect(created.organisers).to include(organiser)
      expect(created.chapter).to eq(workshop.chapter)
    end

    it 'does not raise when organiser_ids are blank' do
      chapter_organiser = Fabricate(:member)
      chapter_organiser.add_role(:organiser, workshop.chapter)

      expect do
        post :create, params: {
          workshop: {
            chapter_id: workshop.chapter.id,
            local_date: (Time.zone.now + 1.week).strftime('%d/%m/%Y'),
            local_time: '15:00', local_end_time: '17:00',
            virtual: '1', slack_channel: 'workshop-channel',
            slack_channel_link: 'https://codebar.slack.link/workshop-channel',
            coach_spaces: 5, student_spaces: 15,
            host: nil
          }
        }
      end.not_to raise_error
      created = Workshop.unscoped.order(:id).last
      expect(created.reload.organisers).to include(chapter_organiser)
    end

    it 'defaults to chapter organisers when the form sends only the blank sentinel' do
      chapter_organiser = Fabricate(:member)
      chapter_organiser.add_role(:organiser, workshop.chapter)

      post :create, params: {
        workshop: {
          chapter_id: workshop.chapter.id,
          local_date: (Time.zone.now + 1.week).strftime('%d/%m/%Y'),
          local_time: '15:00', local_end_time: '17:00',
          virtual: '1', slack_channel: 'workshop-channel',
          slack_channel_link: 'https://codebar.slack.link/workshop-channel',
          coach_spaces: 5, student_spaces: 15,
          host: nil, organisers: ['']
        }
      }

      created = Workshop.unscoped.order(:id).last
      expect(flash[:warning]).to be_nil
      expect(response).to redirect_to(admin_workshop_path(created))
      expect(created.organisers).to include(chapter_organiser)
    end

    it 'rejects a scalar organiser value before creating the workshop' do
      expect do
        post :create, params: {
          workshop: {
            chapter_id: workshop.chapter.id,
            local_date: (Time.zone.now + 1.week).strftime('%d/%m/%Y'),
            local_time: '15:00', local_end_time: '17:00',
            virtual: '1', slack_channel: 'workshop-channel',
            slack_channel_link: 'https://codebar.slack.link/workshop-channel',
            coach_spaces: 5, student_spaces: 15,
            host: nil, organisers: 'not-an-array'
          }
        }
      end.not_to change(Workshop, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('organiser_ids must be an array of ids')
    end
  end

  describe 'PATCH #update organiser revocation' do
    let(:existing_organiser) { Fabricate(:member) }
    let(:new_organiser) { Fabricate(:member) }

    def update_workshop(organisers: :omitted, **attributes)
      submitted_organisers = organisers == :omitted ? {} : { organisers: }
      patch :update, params: { id: workshop.id, workshop: workshop_update_attributes.merge(attributes, submitted_organisers) }
    end

    def workshop_update_attributes
      date = workshop.date_and_time
      {
        local_date: date.strftime('%d/%m/%Y'),
        local_time: date.strftime('%H:%M'),
        local_end_time: (date + 2.hours).strftime('%H:%M'),
        host: workshop.host&.id || ''
      }
    end

    it 'revokes removed organisers after update' do
      existing_organiser.add_role(:organiser, workshop)
      new_organiser.add_role(:organiser, workshop.chapter)
      update_workshop(organisers: [new_organiser.id.to_s])
      workshop.reload
      expect(workshop.organisers).to include(new_organiser)
      expect(workshop.organisers).not_to include(existing_organiser)
    end

    it 'accepts a current organiser who does not organise the chapter' do
      existing_organiser.add_role(:organiser, workshop)

      update_workshop(organisers: [existing_organiser.id.to_s])

      expect(response).to redirect_to(admin_workshop_path(workshop))
      expect(workshop.reload.organisers).to include(existing_organiser)
    end

    it 'clears organisers when the form submits only its blank sentinel' do
      chapter_organiser = Fabricate(:member)
      chapter_organiser.add_role(:organiser, workshop.chapter)
      existing_organiser.add_role(:organiser, workshop)

      update_workshop(organisers: [''])

      expect(response).to redirect_to(admin_workshop_path(workshop))
      expect(workshop.reload.organisers).to be_empty
      expect(workshop.organisers).not_to include(chapter_organiser)
    end

    it 'preserves organisers when the request omits the organisers parameter' do
      existing_organiser.add_role(:organiser, workshop)

      update_workshop

      expect(response).to redirect_to(admin_workshop_path(workshop))
      expect(workshop.reload.organisers).to include(existing_organiser)
    end

    it 'rejects a blank scalar organiser value before saving workshop changes' do
      existing_organiser.add_role(:organiser, workshop)
      update_workshop(organisers: '', description: 'Should not save')

      expect(response).to have_http_status(:unprocessable_content)
      expect(workshop.reload.description).not_to eq('Should not save')
      expect(workshop.organisers).to include(existing_organiser)
    end

    it 'rejects an unknown organiser ID before saving workshop changes' do
      update_workshop(organisers: ['999999999'], description: 'Should not save')

      expect(response).to have_http_status(:unprocessable_content)
      expect(workshop.reload.description).not_to eq('Should not save')
    end

    it 'rejects a non-chapter organiser before saving workshop changes' do
      outsider = Fabricate(:member)
      update_workshop(organisers: [outsider.id.to_s], description: 'Should not save')

      expect(response).to have_http_status(:unprocessable_content)
      expect(workshop.reload.description).not_to eq('Should not save')
      expect(workshop.organisers).to be_empty
    end
  end

  describe 'DELETE #destroy' do
    context 'when workshop invitations have been sent' do
      before do
        Fabricate(:attending_workshop_invitation, workshop:)
      end

      context "when workshop deletion tried within specific time frame since it's creation" do
        it 'does not delete the workshop' do
          expect do
            delete :destroy, params: { id: workshop.id }
          end.not_to change(Workshop, :count)
        end

        it "displays workshop can't be deleted related flash message" do
          delete :destroy, params: { id: workshop.id }

          expect(flash[:notice]).to eq(I18n.t('admin.workshop.destroy.failure'))
        end
      end

      context "when workshop deletion tried outside specific time frame since it's creation" do
        it 'does not delete the workshop' do
          new_current_time = 1.day + Workshop::DELETION_WINDOW

          travel new_current_time do
            expect do
              delete :destroy, params: { id: workshop.id }
            end.not_to change(Workshop, :count)
          end
        end

        it "displays workshop can't be deleted related flash message" do
          new_current_time = 1.day + Workshop::DELETION_WINDOW

          travel new_current_time do
            delete :destroy, params: { id: workshop.id }
          end

          expect(flash[:notice]).to eq(I18n.t('admin.workshop.destroy.failure'))
        end
      end
    end

    context "when workshop invitations haven't been sent" do
      context "when workshop deletion tried within specific time frame since it's creation" do
        it 'successfully deletes the workshop' do
          expect do
            delete :destroy, params: { id: workshop.id }
          end.to change(Workshop, :count).by(-1)
        end

        it 'displays workshop deleted successfully related flash message' do
          delete :destroy, params: { id: workshop.id }

          expect(flash[:notice]).to eq(I18n.t('admin.workshop.destroy.success'))
        end
      end

      context "when workshop deletion tried outside specific time frame since it's creation" do
        it 'does not delete the workshop' do
          new_current_time = 1.day + Workshop::DELETION_WINDOW

          travel new_current_time do
            expect do
              delete :destroy, params: { id: workshop.id }
            end.not_to change(Workshop, :count)
          end
        end

        it "displays workshop can't be deleted related flash message" do
          new_current_time = 1.day + Workshop::DELETION_WINDOW

          travel new_current_time do
            delete :destroy, params: { id: workshop.id }
          end

          expect(flash[:notice]).to eq(I18n.t('admin.workshop.destroy.failure'))
        end
      end
    end
  end

  describe 'GET #new' do
    render_views

    it 'renders with native date and time inputs for main and RSVP fields' do
      get :new

      expect(response.body).to include('type="date"')
      expect(response.body).to include('type="time"')
      expect(response.body.scan('type="date"').size).to be >= 3 # main date + RSVP open + RSVP close
      expect(response.body.scan('type="time"').size).to be >= 3 # main time + RSVP open + RSVP close
    end
  end

  describe 'GET #edit' do
    render_views

    it 'lists a current organiser who does not organise the chapter' do
      current_organiser = Fabricate(:member, name: 'Ada', surname: 'Lovelace')
      current_organiser.add_role(:organiser, workshop)

      get :edit, params: { id: workshop.id }

      expect(response.body).to include('Ada Lovelace')
    end

    it 'includes a blank organiser value so deselecting all submits an empty selection' do
      get :edit, params: { id: workshop.id }

      html = Nokogiri::HTML(response.body)
      expect(html.css('input[type="hidden"][name="workshop[organisers][]"][value=""]')).to be_present
    end

    it 'pre-fills main date and time values in ISO format' do
      get :edit, params: { id: workshop.id }

      expect(response.body).to include("value=\"#{workshop.date_and_time.strftime('%Y-%m-%d')}\"")
      expect(response.body).to include("value=\"#{workshop.time.strftime('%H:%M')}\"")
    end

    context 'with RSVP windows set' do
      let(:workshop) do
        Fabricate(:workshop,
                  rsvp_opens_at: 1.day.from_now,
                  rsvp_closes_at: 2.days.from_now)
      end

      it 'pre-fills RSVP date and time values in ISO format' do
        get :edit, params: { id: workshop.id }

        expect(response.body).to include("value=\"#{workshop.rsvp_opens_at.strftime('%Y-%m-%d')}\"")
        expect(response.body).to include("value=\"#{workshop.rsvp_opens_at.strftime('%H:%M')}\"")
        expect(response.body).to include("value=\"#{workshop.rsvp_closes_at.strftime('%Y-%m-%d')}\"")
        expect(response.body).to include("value=\"#{workshop.rsvp_closes_at.strftime('%H:%M')}\"")
      end
    end
  end
end
