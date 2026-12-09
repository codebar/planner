# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Admin cancels a workshop', :js do
  let(:organiser) { Fabricate(:member) }
  let(:workshop) { Fabricate(:workshop, date_and_time: 3.days.from_now, ends_at: 3.days.from_now + 2.hours) }

  before do
    Fabricate(:workshop_invitation, workshop:, role: 'Student', attending: true, automated_rsvp: true)
    waitlisted = Fabricate(:workshop_invitation, workshop:, role: 'Coach', attending: nil)
    WaitingList.add(waitlisted, true)
    organiser.add_role(:organiser, workshop.chapter)
    login(organiser)
  end

  it 'unlocks the confirmation submit button only when CANCEL <id> matches' do
    visit admin_workshop_path(workshop)
    find('[data-test="cancel-workshop-button"]').click

    within('#cancel-workshop-modal') do
      expect(page).to have_text("Cancel Workshop ##{workshop.id}")
      expect(page).to have_text('2 members will be emailed immediately:')
      expect(page).to have_button('Cancel workshop & notify 2 members', disabled: true)

      fill_in 'cancellation[confirmation]', with: 'CANCEL 0'
      expect(page).to have_button('Cancel workshop & notify 2 members', disabled: true)

      fill_in 'cancellation[confirmation]', with: "CANCEL #{workshop.id}"
      expect(page).to have_button('Cancel workshop & notify 2 members', disabled: false)
    end
  end

  it 'cancels the workshop with an optional note and updates admin and public pages' do
    visit admin_workshop_path(workshop)
    find('[data-test="cancel-workshop-button"]').click

    within('#cancel-workshop-modal') do
      fill_in 'cancellation[reason]', with: 'Host office closed unexpectedly'
      fill_in 'cancellation[confirmation]', with: "CANCEL #{workshop.id}"
      click_button 'Cancel workshop & notify 2 members'
    end

    expect(page).to have_text('Workshop cancelled. Cancellation emails are being sent to 2 members.')
    expect(page).to have_css('[data-test="admin-workshop-cancelled-banner"]')
    expect(page).to have_text('Host office closed unexpectedly')
    expect(page).to have_no_css('[data-test="cancel-workshop-button"]')

    visit workshop_path(workshop)
    expect(page).to have_css('[data-test="workshop-cancelled-banner"]')
    expect(page).to have_text('Host office closed unexpectedly')
    expect(page).to have_no_button('Attend as a student')
  end
end
