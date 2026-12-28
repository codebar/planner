# frozen_string_literal: true

module Workshops
  class Canceller
    MAX_REASON_LENGTH = 500

    Result = Data.define(:status, :workshop, :notified_count, :error) do
      def cancelled? = status == :cancelled
      def already_cancelled? = status == :already_cancelled
      def invalid_confirmation? = status == :invalid_confirmation
      def not_cancellable? = status == :not_cancellable
      def reason_too_long? = status == :reason_too_long
    end

    def self.call(...)
      new(...).call
    end

    def initialize(workshop:, actor:, confirmation:, reason: nil, notifier: InvitationManager.new)
      @workshop = workshop
      @actor = actor
      @confirmation = confirmation
      @reason = normalize_reason(reason)
      @notifier = notifier
    end

    def call
      precheck = validate_inputs
      return precheck if precheck

      outcome = persist_cancellation
      return outcome unless outcome.cancelled?

      notify_and_record(outcome)
    end

    private

    def validate_inputs
      return result(:invalid_confirmation, error: invalid_confirmation_error) unless confirmation_valid?
      return result(:reason_too_long, error: reason_too_long_error) if reason_too_long?

      nil
    end

    def persist_cancellation
      @workshop.with_lock do
        return result(:already_cancelled) if @workshop.cancelled?
        return result(:not_cancellable) unless @workshop.cancellable?

        notified_count = CancellationSummary.recipients_for(@workshop).size
        mark_cancelled!
        result(:cancelled, notified_count:)
      end
    end

    def mark_cancelled!
      @workshop.update!(
        cancelled_at: Time.current,
        cancelled_by: @actor,
        cancellation_reason: @reason
      )
    end

    def notify_and_record(outcome)
      MemberActivityRecorder.record(actor: @actor, key: 'workshop.cancelled', trackable: @workshop)
      @notifier.send_workshop_cancellation_emails(@workshop, @actor&.id)
      outcome
    end

    def confirmation_valid?
      @confirmation.to_s.strip == @workshop.cancellation_confirmation_phrase
    end

    def reason_too_long?
      @reason.present? && @reason.length > MAX_REASON_LENGTH
    end

    def normalize_reason(reason)
      reason.to_s.strip.presence
    end

    def invalid_confirmation_error
      I18n.t('admin.workshop.cancel.invalid_confirmation', phrase: @workshop.cancellation_confirmation_phrase)
    end

    def reason_too_long_error
      I18n.t('admin.workshop.cancel.reason_too_long', max: MAX_REASON_LENGTH)
    end

    def result(status, notified_count: 0, error: nil)
      Result.new(status:, workshop: @workshop, notified_count:, error:)
    end
  end
end
