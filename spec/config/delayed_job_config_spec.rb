# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Delayed job configuration' do # rubocop:disable RSpec/DescribeClass
  describe 'signal handling' do
    it 'lets TERM finish the current job instead of failing it' do
      expect(Delayed::Worker.raise_signal_exceptions).to be_falsey
    end
  end

  describe 'working off the queue' do
    # Delayed::Worker.new rebuilds the global lifecycle, so put back the one other examples rely on.
    around do |example|
      delay_jobs = Delayed::Worker.delay_jobs
      lifecycle = Delayed::Worker.lifecycle
      Delayed::Worker.delay_jobs = true
      example.run
    ensure
      Delayed::Worker.delay_jobs = delay_jobs
      Delayed::Worker.instance_variable_set(:@lifecycle, lifecycle)
    end

    it 'runs a queued job with the configured logger and removes it from the queue' do
      performed = []
      stub_const('QueuedJob', Class.new(ApplicationJob) { define_method(:perform) { |arg| performed << arg } })
      QueuedJob.perform_later('hello')

      expect(performed).to be_empty
      expect(Delayed::Worker.new.work_off).to eq([1, 0])
      expect(performed).to eq(['hello'])
      expect(Delayed::Job.count).to eq(0)
    end

    it 'does not send the permanent failure warning to Rollbar' do
      allow(Rollbar).to receive(:warning)
      stub_const('FailingJob', Class.new(ApplicationJob) { define_method(:perform) { raise 'boom' } })
      FailingJob.perform_later
      Delayed::Job.last.update!(attempts: Delayed::Worker.max_attempts - 1)

      expect(Delayed::Worker.new.work_off).to eq([0, 1])
      expect(Delayed::Job.last).to be_failed
      expect(Rollbar).not_to have_received(:warning)
    end
  end

  describe 'failure reporting' do
    let(:job) do
      instance_double(
        Delayed::Job,
        id: 42,
        attempts: 3,
        last_error: "SIGTERM\n/app/vendor/bundle/...",
        handler: "--- !ruby/object:InvitationManager {}\nmethod_name: send_event_emails"
      )
    end

    it 'reports permanently failed jobs to Rollbar' do
      allow(Rollbar).to receive(:warning)

      Delayed::Worker.lifecycle.run_callbacks(:failure, nil, job) { nil }

      expect(Rollbar).to have_received(:warning).with(
        'Delayed job permanently failed',
        job_id: 42,
        attempts: 3,
        error: 'SIGTERM',
        handler: '--- !ruby/object:InvitationManager {}'
      )
    end
  end
end
