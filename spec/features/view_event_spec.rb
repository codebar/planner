require 'rails_helper'

RSpec.feature 'viewing an event' do
  let(:closed_event) { Fabricate(:event, confirmation_required: true, surveys_required: true) }
  let(:open_event) { Fabricate(:event, confirmation_required: false, surveys_required: false) }

  context 'with a survey and verification of spot' do
    before do
      visit event_path(closed_event)
    end

    context 'when a non authenticated user' do
      scenario 'a user can view an event' do
        expect(page).to have_text(closed_event.name)
        expect(page).to have_text(closed_event.description)
        expect(page).to have_text(closed_event.schedule)
      end

      scenario 'a student cannot RSVP if they are not logged in' do
        expect(page).to have_link('Log in')
        expect(page).to have_link('Join our community')
        expect(page).to have_no_link('Attend as a student')
      end

      scenario 'a coach cannot RSVP if they are not logged in' do
        expect(page).to have_link('Log in')
        expect(page).to have_link('Join our community')
        expect(page).to have_no_link('Attend as a coach')
      end

      scenario 'event link preview meta tags' do
        expect(find("meta[property='og:title']", visible: false)[:content]).to eq(closed_event.name)
        images = all("meta[property='og:image']", visible: false).map { |tag| tag[:content] }
        expect(images).to eq([URI.join(current_url, closed_event.venue.avatar.url).to_s])
        expect(find("meta[property='og:description']", visible: false)[:content]).to eq(closed_event.description)
        expect(find("meta[property='event:start_time']", visible: false)[:content]).to be_present
      end
    end

    context 'when an authenticated user' do
      let(:member) { Fabricate(:member) }

      before do
        login_mock_omniauth(member, 'Log in')
      end

      context 'when user can RSVP to an event' do
        scenario 'as a Coach' do
          expect(page).to have_current_path(event_path(closed_event), ignore_query: true)

          click_on 'Attend as a coach'
          click_on 'RSVP'

          expect(page).to have_text('Your spot has not yet been confirmed. We will verify your attendance after you complete the questionnaire.')
        end

        scenario 'as a Student' do
          expect(page).to have_current_path(event_path(closed_event), ignore_query: true)

          click_on 'Attend as a student'
          click_on 'RSVP'

          expect(page).to have_text('Your spot has not yet been confirmed. We will verify your attendance after you complete the questionnaire.')
        end
      end

      context 'when user can not RSVP to an event' do
        it 'that is now in the past' do
          expect(page).to have_current_path(event_path(closed_event), ignore_query: true)

          travel_into_the_future = Time.zone.now + 3.days
          allow(Time).to receive(:now).and_return(travel_into_the_future)
          visit event_path(closed_event)

          expect(page).to have_text('This event has already occurred.')
          expect(page).to have_no_button('Attend as a coach')
          expect(page).to have_no_button('Attend as a student')
        end
      end
    end
  end

  context 'without a survey or spot verification' do
    before do
      visit event_path(open_event)
    end

    context 'when an authenticated user' do
      let(:member) { Fabricate(:member) }

      before do
        login_mock_omniauth(member, 'Log in')
      end

      context 'when user can RSVP to an event' do
        scenario 'as a Coach' do
          expect(page).to have_current_path(event_path(open_event), ignore_query: true)

          click_on 'Attend as a coach'
          click_on 'RSVP'

          expect(page).to have_text("Your spot has been confirmed for #{open_event.name}! We look forward to seeing you there")
          expect(page).to have_no_text('We will verify your attendance after you complete the questionnaire!')
        end

        scenario 'as a Student' do
          expect(page).to have_current_path(event_path(open_event), ignore_query: true)

          click_on 'Attend as a student'
          click_on 'RSVP'

          expect(page).to have_text("Your spot has been confirmed for #{open_event.name}! We look forward to seeing you there")
          expect(page).to have_no_text('We will verify your attendance after you complete the questionnaire!')
        end
      end

      context 'when user can not RSVP to an event' do
        it 'that is now in the past' do
          expect(page).to have_current_path(event_path(open_event), ignore_query: true)

          travel_into_the_future = Time.zone.now + 3.days
          allow(Time).to receive(:now).and_return(travel_into_the_future)
          visit event_path(open_event)

          expect(page).to have_text('This event has already occurred.')
          expect(page).to have_no_button('Attend as a coach')
          expect(page).to have_no_button('Attend as a student')
        end
      end

      scenario 'is redirected to the event invitation page if they have RSVPed' do
        invitation = Fabricate(:attending_event_invitation, event: open_event, member:)
        visit event_path(open_event)

        expect(page).to have_current_path(event_invitation_path(open_event, invitation.token), ignore_query: true)
      end
    end
  end
end
