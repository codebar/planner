# frozen_string_literal: true

module Admin
  module Workshops
    class CancellationsController < Admin::ApplicationController
      def create
        @workshop = Workshop.find(params[:workshop_id])
        authorize @workshop, :cancel?

        outcome = ::Workshops::Canceller.call(
          workshop: @workshop,
          actor: current_user,
          confirmation: cancellation_params[:confirmation],
          reason: cancellation_params[:reason]
        )

        redirect_to admin_workshop_path(@workshop), **redirect_flash(outcome)
      end

      private

      def cancellation_params
        params.expect(cancellation: %i[confirmation reason])
      rescue ActionController::ParameterMissing
        {}
      end

      def redirect_flash(outcome)
        return { notice: cancelled_notice(outcome.notified_count) } if outcome.cancelled?

        { flash: { warning: warning_message(outcome) } }
      end

      def cancelled_notice(count)
        return t('admin.workshop.cancel.success_no_recipients') if count.zero?

        t('admin.workshop.cancel.success', count:)
      end

      def warning_message(outcome)
        return outcome.error if outcome.error.present?
        return t('admin.workshop.cancel.already_cancelled') if outcome.already_cancelled?

        t('admin.workshop.cancel.not_cancellable')
      end
    end
  end
end
