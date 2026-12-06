# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Scout APM wiring' do # rubocop:disable RSpec/DescribeClass
  describe 'the application middleware stack' do
    it 'runs every request through ScoutApm::Middleware' do
      expect(Rails.application.middleware.map(&:name)).to include('ScoutApm::Middleware')
    end
  end

  describe ScoutApm::Middleware do
    subject(:middleware) { described_class.new(app) }

    let(:app) { ->(_env) { [200, { 'Content-Type' => 'text/plain' }, ['ok']] } }
    let(:env) { Rack::MockRequest.env_for('/') }

    it 'returns the app response unchanged' do
      expect(middleware.call(env)).to eq([200, { 'Content-Type' => 'text/plain' }, ['ok']])
    end

    it 'does not raise when the agent cannot start' do
      expect { middleware.call(env) }.not_to raise_error
    end
  end

  describe 'the agent' do
    it 'stays stopped when no monitoring configuration is present' do
      expect(ScoutApm::Agent.instance.context).not_to be_started
    end
  end
end
