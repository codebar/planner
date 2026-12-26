# frozen_string_literal: true

module WorkshopCancellationDemoSeeder
  DEMO_DESCRIPTION = 'Cancel Workshop Demo — hands-on HTML, CSS, JavaScript, Ruby & Python workshop.'
  COMPANION_DESCRIPTION = 'Regular weekly codebar workshop — remains listed after cancelling the demo workshop.'
  ROSTER = [
    { name: 'Amara', surname: 'Okafor', role: 'Student', tutorial: 'HTML & CSS',
      note: 'Flexbox layout', status: :attending },
    { name: 'Elena', surname: 'Rossi', role: 'Student', tutorial: 'Ruby',
      note: 'Arrays and hashes', status: :attending },
    { name: 'Fatima', surname: 'Zahra', role: 'Student', tutorial: 'JavaScript',
      note: 'DOM events', status: :attending },
    { name: 'Ben', surname: 'Coyle', role: 'Coach', tutorial: nil,
      note: 'Frontend & accessibility', status: :attending },
    { name: 'Priya', surname: 'Patel', role: 'Coach', tutorial: nil,
      note: 'Ruby & Python', status: :attending },
    { name: 'Liam', surname: 'Chen', role: 'Student', tutorial: 'Python',
      note: 'Getting started', status: :waitlisted },
    { name: 'Chidi', surname: 'Eze', role: 'Coach', tutorial: nil,
      note: 'Rails & SQL', status: :waitlisted }
  ].freeze

  module_function

  def run!
    chapter = find_or_create_chapter
    hosts = Sponsor.joins(:address).limit(2).to_a
    raise('No sponsor with an address found; run db:seed first.') if hosts.empty?

    organiser = find_or_create_organiser(chapter)
    workshop = reset_workshop(chapter, hosts.first, organiser, description: DEMO_DESCRIPTION, days_ahead: 3)
    companion = reset_workshop(chapter, hosts.last, organiser, description: COMPANION_DESCRIPTION, days_ahead: 10)
    first_invitation = seed_roster(workshop)
    print_summary(workshop, companion, organiser, first_invitation)
  end

  def find_or_create_chapter
    Chapter.find_by(name: 'London') || Chapter.active.first ||
      Chapter.create!(name: 'London', email: 'london@codebar.io', city: 'London', time_zone: 'London', active: true)
  end

  def find_or_create_organiser(chapter)
    email = 'cancel-demo-organiser@codebar.io'
    member = Member.find_by(email: 'organiser@codebar.io') || Member.find_or_create_by!(email:) do |m|
      m.assign_attributes(name: 'Alex', surname: 'Organiser', about_you: 'Chapter organiser',
                          accepted_toc_at: Time.zone.now)
      m.auth_services.build(provider: 'codebar', uid: "cancel-demo-#{email}")
    end
    member.add_role(:admin)
    member.add_role(:organiser, chapter)
    member
  end

  def reset_workshop(chapter, host, organiser, description:, days_ahead:)
    workshop = Workshop.find_by(description:) || Workshop.new(chapter:, description:)
    clear_existing_invitations(workshop) if workshop.persisted?
    day = days_ahead.days.from_now
    workshop.update!(date_and_time: day.change(hour: 18, min: 30), ends_at: day.change(hour: 21, min: 0),
                     invitable: true, virtual: false, selected_host_id: host.id,
                     cancelled_at: nil, cancelled_by_id: nil, cancellation_reason: nil)
    WorkshopSponsor.find_or_create_by!(workshop:, sponsor: host).update!(host: true)
    organiser.add_role(:organiser, workshop)
    workshop
  end

  def clear_existing_invitations(workshop)
    WaitingList.where(invitation_id: workshop.invitations.select(:id)).delete_all
    workshop.invitations.destroy_all
    workshop.invitation_logs.destroy_all
  end

  def seed_roster(workshop)
    ROSTER.filter_map do |spec|
      inv = create_invitation(workshop, spec)
      inv if spec[:status] == :attending
    end.first
  end

  def create_invitation(workshop, spec)
    member = find_or_create_member(spec)
    attrs = { workshop:, member:, role: spec[:role], tutorial: spec[:tutorial], note: spec[:note] }
    if spec[:status] == :attending
      return WorkshopInvitation.create!(attrs.merge(attending: true, automated_rsvp: true, rsvp_time: 1.day.ago))
    end

    inv = WorkshopInvitation.create!(attrs.merge(attending: nil))
    WaitingList.add(inv, true)
    inv
  end

  def find_or_create_member(spec)
    email = "cancel-demo-#{spec[:name].downcase}@codebar.io"
    Member.find_or_create_by!(email:) do |m|
      m.assign_attributes(name: spec[:name], surname: spec[:surname],
                          about_you: "#{spec[:role]} demo attendee", accepted_toc_at: Time.zone.now)
      m.auth_services.build(provider: 'codebar', uid: "cancel-demo-#{spec[:name].downcase}")
    end
  end

  def print_summary(workshop, companion, organiser, invitation)
    puts "\nWorkshop Cancellation Demo Ready (2 upcoming workshops)!"
    puts '  Upcoming List:  http://localhost:3000/events/upcoming'
    puts "  Cancel Target:  http://localhost:3000/admin/workshops/#{workshop.id} (confirm: CANCEL #{workshop.id})"
    puts "  Public URL:     http://localhost:3000/workshops/#{workshop.id}"
    puts "  Invitation URL: http://localhost:3000/invitation/#{invitation.token}"
    puts "  Companion URL:  http://localhost:3000/workshops/#{companion.id} (stays listed)"
    puts '  Email Preview:  http://localhost:3000/rails/mailers/workshop_invitation_mailer/cancelled'
    puts "  Organiser:      #{organiser.email}"
  end
end

namespace :workshop_cancellation do
  desc 'Seed two repeatable upcoming workshops for testing workshop cancellation'
  task demo: :environment do
    abort 'workshop_cancellation:demo can only run in development.' unless Rails.env.development?

    WorkshopCancellationDemoSeeder.run!
  end
end
