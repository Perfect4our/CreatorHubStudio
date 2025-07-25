require 'rails_helper'

describe PagesHelper, type: :helper do
  describe '#demo_recent_views_48hr' do
    it 'returns empty structure when fewer than two entries' do
      expect(helper.demo_recent_views_48hr([])).to eq(labels: [], data: [])
      single = [double(total_views: 100)]
      expect(helper.demo_recent_views_48hr(single)).to eq(labels: [], data: [])
    end

    it 'returns 48 interpolated values with correct labels' do
      t1 = double(total_views: 1000)
      t2 = double(total_views: 2000)
      result = helper.demo_recent_views_48hr([t1, t2])
      expect(result[:data].size).to eq(48)
      expect(result[:labels].first).to eq('0h')
      expect(result[:labels].last).to eq('47h')
      # Check first and last data points
      expect(result[:data].first).to eq(1000)
      expect(result[:data].last).to eq(2000)
    end
  end

  describe '#demo_kpis_for' do
    it 'scales demo KPIs with the range length' do
      kpi_7  = helper.demo_kpis_for(:last_7,  6.days.ago.to_date,  Date.yesterday)
      kpi_28 = helper.demo_kpis_for(:last_28, 27.days.ago.to_date, Date.yesterday)
      expect(kpi_28[:views]).to be > kpi_7[:views]
      expect(kpi_28[:revenue]).to be > kpi_7[:revenue]
    end
  end
end 