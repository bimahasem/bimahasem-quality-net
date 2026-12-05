# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'AUD-01: Candidate Invite URL Seam', type: :model do
  let!(:org) do
    Organization.create!(
      name: 'Acme Hiring',
      scheme: 'acme-hiring',
      identifier: 'acme-hiring',
      host: 'acme.example.com'
    )
  end

  let!(:assessment) do
    Current.using(organization: org, tenant_id: org.id) do
      Assessment.create!(
        name: 'Backend Engineer Screen',
        time_limit_min: 30,
        created_by: 1
      )
    end
  end

  let!(:session) do
    Current.using(organization: org, tenant_id: org.id) do
      Session.create!(assessment: assessment, candidate_name: 'Jane Candidate')
    end
  end

  it 'points to the web frontend origin (5173) rather than the backend API port (3001)' do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('APP_BASE_URL', anything).and_return('http://localhost:3001')

    expect(session.invite_url).to eq("http://localhost:5173/interview/#{session.invite_token}")
    expect(session.invite_url).not_to include(':3001')
  end

  it 'uses FRONTEND_URL when explicitly configured for deployment' do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('FRONTEND_URL', anything).and_return('https://interview.example.com')

    expect(session.invite_url).to eq("https://interview.example.com/interview/#{session.invite_token}")
  end
end