# frozen_string_literal: true

module Workshops
  CancellationSummary = Data.define(
    :workshop_id,
    :attending_students_count,
    :attending_coaches_count,
    :waitlisted_students_count,
    :waitlisted_coaches_count,
    :confirmation_phrase
  ) do
    def self.for(workshop)
      attending = role_counts(attending_invitations(workshop))
      waitlisted = role_counts(waitlisted_invitations(workshop))

      new(
        workshop_id: workshop.id,
        attending_students_count: attending.fetch('Student', 0),
        attending_coaches_count: attending.fetch('Coach', 0),
        waitlisted_students_count: waitlisted.fetch('Student', 0),
        waitlisted_coaches_count: waitlisted.fetch('Coach', 0),
        confirmation_phrase: workshop.cancellation_confirmation_phrase
      )
    end

    def self.recipients_for(workshop)
      (attending_invitations(workshop).to_a + waitlisted_invitations(workshop).to_a).uniq(&:member_id)
    end

    def self.attending_invitations(workshop)
      workshop.attendances
    end

    def self.waitlisted_invitations(workshop)
      workshop.invitations
              .on_waiting_list
              .includes(:member)
              .joins(:member)
              .merge(Member.not_banned)
    end

    def self.role_counts(scope)
      scope.unscope(:order).group(:role).count
    end
    private_class_method :role_counts

    def attending_count
      attending_students_count + attending_coaches_count
    end

    def waitlisted_count
      waitlisted_students_count + waitlisted_coaches_count
    end

    def total_recipients_count
      attending_count + waitlisted_count
    end

    def confirmation_matches?(input)
      input.to_s.strip == confirmation_phrase
    end
  end
end
