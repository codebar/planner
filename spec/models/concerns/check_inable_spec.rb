require 'rails_helper'

RSpec.describe CheckInable do
  describe '.word_list' do
    it 'excludes words that would add a dash to a generated code' do
      expect(Workshop.word_list.grep(/-/)).to be_empty
    end
  end

  describe 'check_in_code' do
    it 'is three dash-separated words' do
      code = Fabricate(:workshop).check_in_code

      expect(code.split('-').length).to eq(3)
    end
  end
end
