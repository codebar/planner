# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Delayed job configuration' do # rubocop:disable RSpec/DescribeClass
  describe 'signal handling' do
    it 'lets TERM finish the current job instead of failing it' do
      expect(Delayed::Worker.raise_signal_exceptions).to be_falsey
    end
  end

  describe 'logging' do
    it 'writes the worker log to a standard Logger' do
      expect(Delayed::Worker.logger).to be_an_instance_of(Logger)
    end
  end

  describe 'working off the queue' do
    around do |example|
      delay_jobs = Delayed::Worker.delay_jobs
      Delayed::Worker.delay_jobs = true
      example.run
    ensure
      Delayed::Worker.delay_jobs = delay_jobs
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

    it 'warns Rollbar when a job fails permanently' do
      allow(Rollbar).to receive(:warning)
      stub_const('FailingJob', Class.new(ApplicationJob) { define_method(:perform) { raise 'boom' } })
      FailingJob.perform_later
      job = Delayed::Job.last
      job.update!(attempts: Delayed::Worker.max_attempts - 1)

      expect(Delayed::Worker.new.work_off).to eq([0, 1])
      expect(job.reload).to be_failed
      expect(Rollbar).to have_received(:warning).once.with(
        'Delayed job permanently failed',
        job_id: job.id,
        attempts: 3,
        error: 'boom',
        handler: '--- !ruby/object:ActiveJob::QueueAdapters::DelayedJobAdapter::JobWrapper'
      )
    end
  end
end
