require 'rails_helper'

RSpec.describe Admin::MeetingsController do
  let(:member) { Fabricate(:member) }
  let(:meeting) { Fabricate(:meeting) }

  before do
    member.add_role(:organiser, meeting)
    login(member)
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
      get :edit, params: { id: meeting.slug }

      expect(response.body).to include("value=\"#{meeting.date_and_time.strftime('%Y-%m-%d')}\"")
      expect(response.body).to include("value=\"#{meeting.time.strftime('%H:%M')}\"")
    end
  end

  describe 'GET #edit organiser options' do
    render_views

    it 'lists chapter organisers who are not organisers of the meeting yet' do
      chapter = Fabricate(:chapter)
      organiser = Fabricate(:member, name: 'Ada', surname: 'Lovelace')
      organiser.add_role(:organiser, chapter)
      meeting.chapters = [chapter]

      get :edit, params: { id: meeting.slug }

      expect(response.body).to include('Ada Lovelace')
    end

    it 'keeps the organiser field for a meeting with organisers but no chapters' do
      member.add_role(:organiser, meeting)
      meeting.chapters = []

      get :edit, params: { id: meeting.slug }

      expect(response.body).to include('meeting_organisers')
    end

    it 'renders no organiser field for a meeting without chapters or organisers' do
      bare_meeting = Fabricate(:meeting)

      get :edit, params: { id: bare_meeting.slug }

      expect(response.body).not_to include('meeting_organisers')
    end
  end

  def meeting_attributes(name: meeting.name)
    {
      name:,
      slug: meeting.slug,
      local_date: meeting.date_and_time.strftime('%d/%m/%Y'),
      local_time: meeting.date_and_time.strftime('%H:%M'),
      local_end_time: meeting.ends_at.strftime('%H:%M'),
      venue_id: meeting.venue_id
    }
  end

  def update_meeting(**overrides)
    put :update, params: { id: meeting.slug, meeting: meeting_attributes.merge(overrides) }
  end

  describe 'chapter assignment' do
    let(:chapter) { Fabricate(:chapter) }
    let(:other_chapter) { Fabricate(:chapter) }

    it 'assigns the submitted chapters' do
      update_meeting(chapters: [chapter.id.to_s])

      expect(meeting.reload.chapters).to contain_exactly(chapter)
    end

    it 'leaves the chapters unchanged when the parameter is absent' do
      meeting.chapters = [chapter]

      update_meeting

      expect(meeting.reload.chapters).to contain_exactly(chapter)
    end

    it 'clears the chapters for the blank sentinel' do
      meeting.chapters = [chapter, other_chapter]

      update_meeting(chapters: [''])

      expect(meeting.reload.chapters).to be_empty
    end
  end

  describe 'organiser assignment' do
    let(:chapter) { Fabricate(:chapter) }
    let(:chapter_organiser) { Fabricate(:member) }
    let(:other_chapter_organiser) { Fabricate(:member) }

    before do
      meeting.chapters = [chapter]
      chapter_organiser.add_role(:organiser, chapter)
      other_chapter_organiser.add_role(:organiser, Fabricate(:chapter))
    end

    def create_meeting(chapters: :omitted, organisers: :omitted)
      attributes = { name: 'New Meeting', local_date: Time.zone.now.strftime('%d/%m/%Y'),
                     local_time: '11:30', local_end_time: '12:00', venue_id: meeting.venue_id }
      attributes[:chapters] = chapters unless chapters == :omitted
      attributes[:organisers] = organisers unless organisers == :omitted
      post :create, params: { meeting: attributes }
    end

    it 'seeds the roster from the submitted chapters on create' do
      create_meeting(chapters: [chapter.id.to_s])

      expect(Meeting.last.organisers).to contain_exactly(chapter_organiser)
    end

    it 'creates a meeting without organisers when no chapters are submitted' do
      create_meeting

      expect(Meeting.last.organisers).to be_empty
    end

    it 'grants a chapter organiser on update' do
      update_meeting(organisers: [chapter_organiser.id.to_s])

      expect(meeting.reload.organisers).to contain_exactly(chapter_organiser)
    end

    it 'revokes organisers left out of the submission' do
      second_organiser = Fabricate(:member)
      second_organiser.add_role(:organiser, meeting)

      update_meeting(organisers: [chapter_organiser.id.to_s])

      expect(meeting.reload.organisers).to contain_exactly(chapter_organiser)
      expect(second_organiser.has_role?(:organiser, meeting)).to be(false)
      expect(member.has_role?(:organiser, meeting)).to be(false)
    end

    it 'clears the roster for the blank sentinel' do
      update_meeting(organisers: [''])

      expect(meeting.reload.organisers).to be_empty
    end

    it 'preserves the roster when the parameter is omitted' do
      update_meeting

      expect(meeting.reload.organisers).to contain_exactly(member)
    end

    it 'rejects an organiser who organises none of the chapters without writing' do
      update_meeting(organisers: [other_chapter_organiser.id.to_s])

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('Select valid organisers.')
      expect(meeting.reload.organisers).to contain_exactly(member)
    end

    it 'rejects an unknown id without writing' do
      update_meeting(organisers: ['999999999'])

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('Unknown organiser IDs: 999999999')
      expect(meeting.reload.organisers).to contain_exactly(member)
    end

    it 'rejects an ineligible organiser on create without creating a meeting' do
      create_meeting(chapters: [chapter.id.to_s], organisers: [other_chapter_organiser.id.to_s])

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('Select valid organisers.')
      expect(Meeting.find_by(name: 'New Meeting')).to be_nil
    end

    it 'rejects an unknown id on create without creating a meeting' do
      create_meeting(chapters: [chapter.id.to_s], organisers: ['999999999'])

      expect(response).to have_http_status(:unprocessable_content)
      expect(flash[:warning]).to include('Unknown organiser IDs: 999999999')
      expect(Meeting.find_by(name: 'New Meeting')).to be_nil
    end
  end
end
