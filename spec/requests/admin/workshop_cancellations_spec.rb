# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Workshop cancellation end-to-end behaviour' do
  let(:organiser) { Fabricate(:member) }
  let(:workshop) { Fabricate(:workshop, date_and_time: 3.days.from_now, ends_at: 3.days.from_now + 2.hours) }
  let(:student) { Fabricate(:member) }
  let!(:invitation) do
    Fabricate(:workshop_invitation, workshop:, member: student, role: 'Student', attending: true, automated_rsvp: true)
  end

  before do
    organiser.add_role(:organiser, workshop.chapter)
  end

  describe 'POST /admin/workshops/:workshop_id/cancellation' do
    it 'allows a chapter organiser to cancel with the exact CANCEL <id> phrase' do
      login(organiser)

      post admin_workshop_cancellation_path(workshop), params: {
        cancellation: {
          confirmation: "CANCEL #{workshop.id}",
          reason: 'Venue unavailable'
        }
      }

      expect(response).to redirect_to(admin_workshop_path(workshop))
      follow_redirect!
      expect(response.body).to include('This workshop has been cancelled')
      expect(response.body).to include('Venue unavailable')
      expect(workshop.reload).to be_cancelled
    end

    it 'warns and keeps the workshop active when confirmation does not match' do
      login(organiser)

      post admin_workshop_cancellation_path(workshop), params: {
        cancellation: { confirmation: 'CANCEL' }
      }

      expect(response).to redirect_to(admin_workshop_path(workshop))
      expect(workshop.reload).not_to be_cancelled
    end

    it 'denies a non-organiser member' do
      login(student)

      post admin_workshop_cancellation_path(workshop), params: {
        cancellation: { confirmation: "CANCEL #{workshop.id}" }
      }

      expect(workshop.reload).not_to be_cancelled
    end
  end

  context 'when a workshop is cancelled' do
    before do
      Workshops::Canceller.call(
        workshop:,
        actor: organiser,
        confirmation: "CANCEL #{workshop.id}",
        reason: 'Snow storm'
      )
    end

    it 'shows a cancellation banner and hides RSVP actions on the public workshop page' do
      get workshop_path(workshop)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('This workshop has been cancelled')
      expect(response.body).to include('Snow storm')
      expect(response.body).not_to include('Attend as a student')
    end

    it 'shows a cancellation banner on a virtual workshop page' do
      virtual = Fabricate(:virtual_workshop, date_and_time: 3.days.from_now, ends_at: 3.days.from_now + 2.hours)
      Workshops::Canceller.call(workshop: virtual, actor: organiser, confirmation: "CANCEL #{virtual.id}")

      get workshop_path(virtual)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('This workshop has been cancelled')
    end

    it 'shows a cancellation banner and closes RSVP actions on the invitation page' do
      get invitation_path(invitation)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('This workshop has been cancelled')
      expect(response.body).not_to include('I can no longer attend')

      post accept_invitation_path(invitation)
      expect(flash[:notice]).to eq(I18n.t('workshops.cancelled.rsvp_closed'))

      get reject_invitation_path(invitation)
      expect(flash[:notice]).to eq(I18n.t('workshops.cancelled.rsvp_closed'))
    end

    it 'blocks public RSVP and waiting list endpoints' do
      login(student)

      post rsvp_workshop_path(workshop), params: { role: 'Student' }
      expect(flash[:notice]).to eq(I18n.t('workshops.cancelled.rsvp_closed'))

      post invitation_waiting_list_path(invitation)
      expect(flash[:notice]).to eq(I18n.t('workshops.cancelled.rsvp_closed'))
    end

    it 'filters cancelled workshops out of public listings while keeping them in admin views' do
      get upcoming_events_path
      expect(response.body).not_to include(workshop_path(workshop))

      get chapter_path(workshop.chapter.slug)
      expect(response.body).not_to include(workshop_path(workshop))

      expect(DashboardQuery.upcoming_events.values.flatten).not_to include(workshop)
      expect(DashboardQuery.upcoming_events_for_user(student).values.flatten).not_to include(workshop)

      login(organiser)
      get admin_chapter_workshops_path(workshop.chapter)
      expect(response.body).to include(admin_workshop_path(workshop))
      expect(response.body).to include('Cancelled')
    end

    it 'blocks admin invite on a cancelled workshop' do
      login(organiser)

      post admin_workshop_invite_path(workshop), params: { for: 'everyone' }
      expect(response).to redirect_to(admin_workshop_path(workshop))
      expect(flash[:warning]).to eq(I18n.t('admin.workshop.cancelled_cannot_invite'))
    end

    it 'does not block same-day RSVP to another chapter workshop or count as a no-show' do
      expect(student.existing_rsvp_on?(workshop.date_and_time)).to be(false)

      4.times do |i|
        past_cancelled = Fabricate(:workshop, date_and_time: (i + 1).weeks.ago, ends_at: (i + 1).weeks.ago + 2.hours)
        past_cancelled.update!(cancelled_at: (i + 1).weeks.ago - 1.day)
        Fabricate(:workshop_invitation, workshop: past_cancelled, member: student, role: 'Student',
                                        attending: true, attended: nil, automated_rsvp: true)
      end

      expect(student.multiple_no_shows?).to be(false)
      flags = AdminWorkshopAttendeeFlags.for_members([student.id])
      expect(flags.dig(student.id, :flag_to_organisers)).to be(false)
    end
  end
end
