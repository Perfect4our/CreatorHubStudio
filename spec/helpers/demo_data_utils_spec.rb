require 'rails_helper'

class Dummy
  include DemoDataUtils
end

describe DemoDataUtils do
  let(:dummy) { Dummy.new }

  describe '#demo_recent_views_48hr' do
    it 'returns empty array when fewer than two entries' do
      expect(dummy.demo_recent_views_48hr([])).to eq([])
      expect(dummy.demo_recent_views_48hr([double(total_views: 100)])).to eq([])
    end

    it 'returns 48 hourly data points from two days of data' do
      t1 = double(total_views: 240)
      t2 = double(total_views: 480)
      data = dummy.demo_recent_views_48hr([t1, t2])
      expect(data.size).to eq(48)
      # first 24 entries = 240/24 = 10
      expect(data[0, 24]).to all(eq(10))
      # next 24 entries = 480/24 = 20
      expect(data[24, 24]).to all(eq(20))
    end
  end
end 