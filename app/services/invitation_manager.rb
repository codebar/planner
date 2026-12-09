class InvitationManager
  def send_event_emails(event, chapter, initiator_id = nil) # rubocop:disable Metrics/AbcSize
    return unless event.invitable?

    audience = event_audience(event)
    logger = invitation_logger(event, initiator_id, audience, chapter.id)

    result = start_invitation_batch(logger)
    return result if result.is_a?(String)

    total = 0
    begin
      total += invite_coaches_to_event(event, chapter, logger) unless event.audience.eql?('Students')
      total += invite_students_to_event(event, chapter, logger) unless event.audience.eql?('Coaches')
      logger&.finish_batch(total)
    rescue StandardError => e
      Rollbar.error(e, event_id: event.id, chapter_id: chapter.id)
      logger&.fail_batch(e)
      raise
    end
  end
  handle_asynchronously :send_event_emails

  def send_monthly_attendance_reminder_emails(monthly)
    invitees = Member.attending_meeting(monthly)
    invitees.each do |member|
      MeetingInvitationMailer.attendance_reminder(monthly, member).deliver_now
    end
  end
  handle_asynchronously :send_monthly_attendance_reminder_emails

  def send_meeting_emails(meeting)
    meeting.invitees.not_banned.each do |invitee|
      invitation = MeetingInvitation.new(meeting:, member: invitee, role: 'Participant')
      next unless invitation.save

      MeetingInvitationMailer.invite(meeting, invitee, invitation).deliver_now
    rescue StandardError => e
      log_event_meeting_invitation_failure("meeting_id=#{meeting.id}", invitee, e)
    end
  end
  handle_asynchronously :send_meeting_emails

  def send_workshop_attendance_reminders(workshop)
    return if workshop.cancelled?

    workshop_mailer = workshop.virtual? ? VirtualWorkshopInvitationMailer : WorkshopInvitationMailer
    workshop.attendances.not_reminded.each do |invitation|
      workshop_mailer.send(:attending_reminder, workshop, invitation.member, invitation).deliver_later
      invitation.update(reminded_at: Time.zone.now)
    end
  end
  handle_asynchronously :send_workshop_attendance_reminders

  def send_workshop_emails(workshop, audience, initiator_id = nil)
    return unless workshop_invitable?(workshop)

    logger = invitation_logger(workshop, initiator_id, audience, workshop.chapter_id)
    result = start_invitation_batch(logger)
    return result if result.is_a?(String)

    total = 0
    begin
      total += invite_students_to_workshop(workshop, logger) if audience.in?(%w[students everyone])
      total += invite_coaches_to_workshop(workshop, logger) if audience.in?(%w[coaches everyone])
      logger&.finish_batch(total)
    rescue StandardError => e
      logger&.fail_batch(e)
      raise
    end
  end
  handle_asynchronously :send_workshop_emails

  def send_virtual_workshop_emails(workshop, audience, initiator_id = nil)
    return unless workshop_invitable?(workshop)

    logger = invitation_logger(workshop, initiator_id, audience, workshop.chapter_id)
    result = start_invitation_batch(logger)
    return result if result.is_a?(String)

    total = 0
    begin
      total += invite_students_to_virtual_workshop(workshop, logger) if audience.in?(%w[students everyone])
      total += invite_coaches_to_virtual_workshop(workshop, logger) if audience.in?(%w[coaches everyone])
      logger&.finish_batch(total)
    rescue StandardError => e
      logger&.fail_batch(e)
      raise
    end
  end
  handle_asynchronously :send_virtual_workshop_emails

  def send_workshop_waiting_list_reminders(workshop)
    return if workshop.cancelled?

    workshop_mailer = workshop.virtual? ? VirtualWorkshopInvitationMailer : WorkshopInvitationMailer
    workshop.invitations.on_waiting_list.not_reminded.each do |invitation|
      workshop_mailer.send(:waiting_list_reminder, workshop, invitation.member, invitation).deliver_later
      invitation.update(reminded_at: Time.zone.now)
    end
  end
  handle_asynchronously :send_workshop_waiting_list_reminders

  def send_waiting_list_emails(workshop)
    return if workshop.cancelled?

    workshop = WorkshopPresenter.decorate(workshop)

    retrieve_and_notify_waitlisted(workshop, role: 'Coach') if workshop.coach_spaces?
    retrieve_and_notify_waitlisted(workshop, role: 'Student') if workshop.student_spaces?
  end
  handle_asynchronously :send_waiting_list_emails

  def send_workshop_cancellation_emails(workshop, initiator_id = nil)
    return unless workshop.cancelled?

    recipients = Workshops::CancellationSummary.recipients_for(workshop)
    return if recipients.empty?

    deliver_cancellation_batch(workshop, recipients, initiator_id)
  end
  handle_asynchronously :send_workshop_cancellation_emails

  private

  def invite_students_to_event(event, chapter, logger = nil)
    count = 0
    chapter_students(chapter).each do |student|
      invitation = create_event_invitation(event, student, 'Student')
      next unless invitation

      if invitation.previously_new_record?
        count += 1
        send_email_with_logging(logger, student, invitation) do
          EventInvitationMailer.invite_student(event, student, invitation).deliver_later
        end
      else
        logger&.log_skipped(student, invitation, 'Already invited to this event')
      end
    rescue StandardError => e
      log_event_meeting_invitation_failure("event_id=#{event.id}", student, e)
    end
    count
  end

  def invite_coaches_to_event(event, chapter, logger = nil)
    count = 0
    chapter_coaches(chapter).each do |coach|
      invitation = create_event_invitation(event, coach, 'Coach')
      next unless invitation

      if invitation.previously_new_record?
        count += 1
        send_email_with_logging(logger, coach, invitation) do
          EventInvitationMailer.invite_coach(event, coach, invitation).deliver_later
        end
      else
        logger&.log_skipped(coach, invitation, 'Already invited to this event')
      end
    rescue StandardError => e
      log_event_meeting_invitation_failure("event_id=#{event.id}", coach, e)
    end
    count
  end

  def log_event_meeting_invitation_failure(context, member, error)
    Rails.logger.error(
      '[InvitationManager] Failed to create invitation: ' \
      "#{context}, member_id=#{member.id}, " \
      "error=#{error.class.name}: #{error.message}"
    )
  end

  def chapter_students(chapter)
    Member.in_group(chapter.groups.students).distinct
  end

  def chapter_coaches(chapter)
    Member.in_group(chapter.groups.coaches).distinct
  end

  def create_invitation(workshop, member, role)
    # Identity is workshop + member; role applies only on create so a member
    # subscribed as both student and coach gets one invite, not one per role.
    WorkshopInvitation.find_or_create_by!(workshop:, member:) { |invitation| invitation.role = role }
  rescue StandardError => e
    log_invitation_failure(workshop, member, role, e)
    nil
  end

  def create_event_invitation(event, member, role)
    Invitation.find_or_create_by!(event:, member:) { |invitation| invitation.role = role }
  rescue StandardError => e
    log_event_meeting_invitation_failure("event_id=#{event.id}", member, e)
    nil
  end

  def invitation_log_context(workshop)
    { chapter_id: workshop.chapter_id,
      workshop_date: workshop.date_and_time&.utc&.to_date&.iso8601 }
  end

  def log_invitation_failure(workshop, member, role, error)
    Rails.logger.error(
      '[InvitationManager] Failed to create invitation: ' \
      "workshop_id=#{workshop.id}, chapter_id=#{workshop.chapter_id}, " \
      "member_id=#{member.id}, role=#{role}, " \
      "error=#{error.class.name}: #{error.message}"
    )
  end

  def invite_coaches_to_virtual_workshop(workshop, logger = nil)
    invite_members(workshop, logger, chapter_coaches(workshop.chapter)) do |coach, invitation|
      VirtualWorkshopInvitationMailer.invite_coach(workshop, coach, invitation,
                                                   invitation_log_context(workshop)).deliver_later
    end
  end

  def invite_coaches_to_workshop(workshop, logger = nil)
    invite_members(workshop, logger, chapter_coaches(workshop.chapter)) do |coach, invitation|
      WorkshopInvitationMailer.invite_coach(workshop, coach, invitation, invitation_log_context(workshop)).deliver_later
    end
  end

  def invite_students_to_virtual_workshop(workshop, logger = nil)
    invite_members(workshop, logger, chapter_students(workshop.chapter), 'Student') do |student, invitation|
      VirtualWorkshopInvitationMailer.invite_student(workshop, student, invitation,
                                                     invitation_log_context(workshop)).deliver_later
    end
  end

  def invite_students_to_workshop(workshop, logger = nil)
    invite_members(workshop, logger, chapter_students(workshop.chapter), 'Student') do |member, invitation|
      WorkshopInvitationMailer.invite_student(workshop, member, invitation,
                                              invitation_log_context(workshop)).deliver_later
    end
  end

  def invite_members(workshop, logger, members, role = 'Coach')
    count = 0
    members.shuffle.each do |member|
      invitation = create_invitation(workshop, member, role)
      next unless invitation

      if invitation.previously_new_record?
        count += 1
        send_email_with_logging(logger, member, invitation) do
          yield member, invitation
        end
      else
        logger&.log_skipped(member, invitation, 'Already invited to this workshop')
      end
    end
    count
  end

  def retrieve_and_notify_waitlisted(workshop, role:)
    WaitingList.by_workshop(workshop).where_role(role).each do |waiting_list|
      WorkshopInvitationMailer.notify_waiting_list(waiting_list.invitation).deliver_later
      waiting_list.destroy
    end
  end

  def send_email_with_logging(logger, member, invitation)
    if logger
      begin
        yield
        logger.log_success(member, invitation)
      rescue StandardError => e
        logger.log_failure(member, invitation, e)
      end
    else
      yield
    end
  end

  def event_audience(event)
    case event.audience
    when 'Students' then 'students'
    when 'Coaches' then 'coaches'
    else 'everyone'
    end
  end

  def workshop_invitable?(workshop)
    workshop.invitable? && !workshop.cancelled?
  end

  def deliver_cancellation_batch(workshop, recipients, initiator_id)
    logger = invitation_logger(workshop, initiator_id, 'attendees_and_waitlist', workshop.chapter_id,
                               action: :cancellation)
    result = start_invitation_batch(logger)
    return result if result.is_a?(String)

    deliver_cancellation_emails(workshop, recipients, logger)
    logger&.finish_batch(recipients.size)
  rescue StandardError => e
    logger&.fail_batch(e)
    raise
  end

  def deliver_cancellation_emails(workshop, recipients, logger)
    workshop_mailer = workshop.virtual? ? VirtualWorkshopInvitationMailer : WorkshopInvitationMailer
    recipients.each do |invitation|
      send_email_with_logging(logger, invitation.member, invitation) do
        workshop_mailer.cancelled(workshop, invitation.member, invitation).deliver_later
      end
    end
  end

  def invitation_logger(loggable, initiator_id, audience, chapter_id, action: :invite)
    initiator = Member.find_by(id: initiator_id)
    return nil unless initiator

    InvitationLogger.new(loggable, initiator, audience, action, chapter_id:)
  end

  def start_invitation_batch(logger)
    return unless logger

    begin
      logger.start_batch
    rescue ActiveRecord::RecordNotUnique
      'A batch is already running for this loggable and audience'
    end
  end
end
