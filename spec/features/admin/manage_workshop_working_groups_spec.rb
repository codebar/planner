require 'spec_helper'

RSpec.describe 'Managing workshop working groups' do
  let(:organiser) { Fabricate(:member) }
  let(:workshop) { Fabricate(:workshop, date_and_time: 10.minutes.from_now, ends_at: 2.hours.from_now) }

  before do
    organiser.add_role(:organiser, workshop.chapter)
    login(organiser)
  end

  it 'hides Pairings on virtual workshops' do
    virtual = Fabricate(:virtual_workshop, date_and_time: 10.minutes.from_now, ends_at: 2.hours.from_now)
    organiser.add_role(:organiser, virtual.chapter)
    Fabricate(:workshop_invitation, workshop: virtual, role: 'Student', attending: true, attended: true,
                                    checked_in_at: 5.minutes.ago, automated_rsvp: true)

    visit admin_workshop_path(virtual)

    expect(page).to have_text('Virtual Workshop')
    expect(page).to have_no_css('.working-groups-board')
  end

  it 'hides Pairings before the 30-minute check-in window when no groups exist' do
    future = Fabricate(:workshop, date_and_time: 2.hours.from_now, ends_at: 4.hours.from_now)
    organiser.add_role(:organiser, future.chapter)
    Fabricate(:workshop_invitation, workshop: future, role: 'Student', attending: true, automated_rsvp: true)

    visit admin_workshop_path(future)

    expect(page).to have_text('Students')
    expect(page).to have_no_css('.working-groups-board')
  end

  it 'orders solo waiting rows by check-in time while keeping the check-in list alphabetical' do
    zara = Fabricate(:member, name: 'Zara', surname: 'Alpha')
    alice = Fabricate(:member, name: 'Alice', surname: 'Beta')

    Fabricate(:workshop_invitation, workshop:, member: zara, role: 'Student', attending: true, attended: true,
                                    checked_in_at: 10.minutes.ago, automated_rsvp: true,
                                    tutorial: 'Ruby Lesson 2', note: 'Needs help with hashes')
    Fabricate(:workshop_invitation, workshop:, member: alice, role: 'Student', attending: true, attended: true,
                                    checked_in_at: 2.minutes.ago, automated_rsvp: true, tutorial: 'CSS Grid')

    visit admin_workshop_path(workshop)

    within('.working-groups-board') do
      waiting_names = all('.working-group--waiting .working-group-slot__name').map(&:text)
      expect(waiting_names.first).to include('Zara Alpha')
      expect(waiting_names.second).to include('Alice Beta')
      expect(page).to have_text('Ruby Lesson 2')
      expect(page).to have_text('Needs help with hashes')
      expect(page).to have_text('Drop a coach here')
    end

    student_list_names = all('.attendances .row.attendee .col-5 a').map(&:text)
    alice_index = student_list_names.index { |n| n.include?('Alice Beta') }
    zara_index = student_list_names.index { |n| n.include?('Zara Alpha') }
    expect(alice_index).to be < zara_index
  end

  it 'renders multi-student working groups and lets organisers unlink a member into a solo row' do
    inv_zara = Fabricate(:workshop_invitation, workshop:, member: Fabricate(:member, name: 'Zara', surname: 'Alpha'),
                                               role: 'Student', attending: true, attended: true,
                                               checked_in_at: 10.minutes.ago, automated_rsvp: true)
    inv_alice = Fabricate(:workshop_invitation, workshop:, member: Fabricate(:member, name: 'Alice', surname: 'Beta'),
                                                role: 'Student', attending: true, attended: true,
                                                checked_in_at: 2.minutes.ago, automated_rsvp: true)
    inv_coach = Fabricate(:workshop_invitation, workshop:, member: Fabricate(:member, name: 'Bob', surname: 'Coach'),
                                                role: 'Coach', attending: true, attended: true,
                                                checked_in_at: 1.minute.ago, automated_rsvp: true)
    service = WorkingGroups::Service.for(workshop)
    service.on_check_in(inv_coach)
    service.assign(entry_id: inv_alice.id, target_group_id: service.board.groups.first.id)

    visit admin_workshop_path(workshop)
    within('.working-group--paired') do
      expect(page).to have_text('Zara Alpha')
      expect(page).to have_text('Alice Beta')
      expect(page).to have_text('Bob Coach')
      find("button[aria-label^='Move Alice Beta']").click
    end

    expect(page).to have_text('1 group')
    expect(page).to have_text('1 unpaired')
    expect(inv_alice.reload.workshop_working_group).to be_nil
    expect(inv_zara.reload.workshop_working_group).to be_present
  end

  it 'shows the New badge for first-time attendees even after they check in' do
    newbie = Fabricate(:member, name: 'First', surname: 'Timer')
    returning_member = Fabricate(:member, name: 'Regular', surname: 'Attendee')
    past_workshop = Fabricate(:past_workshop)
    Fabricate(:workshop_invitation, workshop: past_workshop, member: returning_member,
                                    role: 'Student', attending: true, attended: true, automated_rsvp: true)

    newbie_inv = Fabricate(:workshop_invitation, workshop:, member: newbie, role: 'Student', attending: true,
                                                 attended: true, checked_in_at: 5.minutes.ago, automated_rsvp: true)
    returning_inv = Fabricate(:workshop_invitation, workshop:, member: returning_member, role: 'Student',
                                                    attending: true, attended: true,
                                                    checked_in_at: 2.minutes.ago, automated_rsvp: true)

    visit admin_workshop_path(workshop)

    within("#working-group-waiting-#{newbie_inv.id}") { expect(page).to have_text('New') }
    within("#working-group-waiting-#{returning_inv.id}") { expect(page).to have_no_text('New') }
  end

  it 'keeps the attendance feedback banner when a board refresh replaces the invitations', :js do
    Fabricate(:workshop_invitation, workshop:, role: 'Student', attending: true, attended: true,
                                    checked_in_at: 5.minutes.ago, automated_rsvp: true)
    WaitingList.add(Fabricate(:workshop_invitation, workshop:, role: 'Student', attending: nil))

    visit admin_workshop_path(workshop)
    expect(page).to have_css('.working-groups-board')

    find('.waiting_list').click
    expect(page).to have_text('You have added', wait: 5)

    # A third attendee only appears in the next board refresh, so the refresh
    # definitely replaced the invitations HTML.
    Fabricate(:workshop_invitation, workshop:, role: 'Student', attending: true)
    page.execute_script("document.dispatchEvent(new Event('visibilitychange'))")

    expect(page).to have_text('3 of', wait: 5)
    expect(page).to have_text('You have added')
  end

  it 'lets organisers edit an attendee note inline on Pairings and keeps Check-in in sync', :js do
    student_inv = Fabricate(:workshop_invitation, workshop:, role: 'Student', attending: true, attended: true,
                                                  checked_in_at: 5.minutes.ago, automated_rsvp: true,
                                                  tutorial: 'Python', note: 'Loops')

    visit admin_workshop_path(workshop)

    within("#working-group-waiting-#{student_inv.id}") do
      click_button 'Edit note'
      expect(page).to have_text('Visible to attendees on the workshop page')
      fill_in 'Note', with: 'Switched to JavaScript today'
      click_button 'Save'
    end

    within("#working-group-waiting-#{student_inv.id}") do
      expect(page).to have_text('Tutorial: Python', wait: 5)
      expect(page).to have_text('Switched to JavaScript today')
    end
    within("#attendee-row-#{student_inv.id}") do
      expect(page).to have_text('Note: Switched to JavaScript today', wait: 5)
    end
  end

  it 'auto-scrolls upward and downward when dragging near viewport edges on a long Pairings list', :js do
    seed_long_pairings_board(workshop, pairs: 14)
    page.current_window.resize_to(1280, 640)
    visit admin_workshop_path(workshop)
    page.execute_script('document.querySelector(".working-groups-unpair-zone").scrollIntoView({ block: "end", behavior: "instant" })')
    start_y = page.evaluate_script('window.scrollY')
    expect(start_y).to be > 200

    dispatch_drag_edge_hover(client_y: 40, start_drag: true)
    expect(page).to have_css('.working-groups-board[data-dragging="true"]')
    up_y = wait_for_scroll_delta(start_y, direction: :up, min_delta: 120)
    expect(up_y).to be < start_y - 100

    dispatch_drag_edge_hover(client_y: 620, start_drag: false)
    down_y = wait_for_scroll_delta(up_y, direction: :down, min_delta: 40)
    expect(down_y).to be > up_y + 40

    page.execute_script(<<~JS)
      const slot = document.querySelector('.working-group--waiting .working-group-slot[data-entry-id]');
      slot.dispatchEvent(new DragEvent('dragend', { bubbles: true, cancelable: true, dataTransfer: window.__scrollTestDt }));
    JS
  end

  def dispatch_drag_edge_hover(client_y:, start_drag:)
    page.execute_script(<<~JS)
      const slot = document.querySelector('.working-group--waiting .working-group-slot[data-entry-id]');
      if (#{start_drag ? 'true' : 'false'}) {
        window.__scrollTestDt = new DataTransfer();
        slot.dispatchEvent(new DragEvent('dragstart', { bubbles: true, cancelable: true, dataTransfer: window.__scrollTestDt }));
      }
      document.dispatchEvent(new DragEvent('dragover', { bubbles: true, cancelable: true, clientX: 200, clientY: #{client_y.to_i}, dataTransfer: window.__scrollTestDt }));
    JS
  end

  def seed_long_pairings_board(target_workshop, pairs:)
    service = WorkingGroups::Service.for(target_workshop)
    pairs.times do |idx|
      base = (35 - (idx * 2)).minutes.ago
      student = Fabricate(:workshop_invitation, workshop: target_workshop, role: 'Student', attending: true,
                                                attended: true, checked_in_at: base, automated_rsvp: true,
                                                tutorial: "Ruby Lesson #{idx}", note: "Working on exercises #{idx}")
      coach = Fabricate(:workshop_invitation, workshop: target_workshop, role: 'Coach', attending: true,
                                              attended: true, checked_in_at: base + 10.seconds, automated_rsvp: true,
                                              note: "Ruby & JavaScript #{idx}")
      service.on_check_in(student)
      service.on_check_in(coach)
    end
    Fabricate(:workshop_invitation, workshop: target_workshop, role: 'Student', attending: true, attended: true,
                                    checked_in_at: 1.minute.ago, automated_rsvp: true,
                                    tutorial: 'JavaScript DOM', note: 'Building an interactive form')
  end

  def wait_for_scroll_delta(origin_y, direction:, min_delta:)
    Timeout.timeout(5) do
      loop do
        current_y = page.evaluate_script('window.scrollY')
        return current_y if direction == :up && current_y < origin_y - min_delta
        return current_y if direction == :down && current_y > origin_y + min_delta

        sleep 0.05
      end
    end
  end
end
