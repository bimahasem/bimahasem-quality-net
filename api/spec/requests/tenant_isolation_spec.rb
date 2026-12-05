# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'AUD-02: Multi-Tenant Portfolio & FitGap Isolation', type: :request do
  let!(:org_a) do
    Organization.create!(
      name: 'Tenant Alpha',
      scheme: 'tenant-alpha',
      identifier: 'tenant-alpha',
      host: 'alpha.example.com'
    )
  end

  let!(:org_b) do
    Organization.create!(
      name: 'Tenant Beta',
      scheme: 'tenant-beta',
      identifier: 'tenant-beta',
      host: 'beta.example.com'
    )
  end

  let(:token_a) { JsonWebToken.encode({ user_id: 101, role: 'admin', scheme: org_a.scheme }) }
  let(:token_b) { JsonWebToken.encode({ user_id: 202, role: 'admin', scheme: org_b.scheme }) }

  let(:headers_a) { { 'Authorization' => "Bearer #{token_a}", 'Accept' => 'application/json' } }
  let(:headers_b) { { 'Authorization' => "Bearer #{token_b}", 'Accept' => 'application/json' } }

  let!(:tenant_a_records) do
    Current.using(organization: org_a, tenant_id: org_a.id) do
      assessment = Assessment.create!(name: 'Alpha Assessment', time_limit_min: 30, created_by: 101)
      session = Session.create!(assessment: assessment, status: 'ended', candidate_name: 'Alice')
      portfolio = Portfolio.create!(session: session, generation_status: 'complete', generated_at: Time.current)
      skill = PortfolioSkill.create!(
        portfolio: portfolio,
        skill_id: 'SK-ENG-001',
        skill_label: 'System Design',
        ai_level: 3,
        ai_confidence: 'high',
        evidence: ['Designed distributed cache'],
        competency_summary: 'Solid architecture reasoning.'
      )
      vacancy = Vacancy.create!(role_title: 'Staff Backend Engineer', created_by: 101)
      report = FitGapReport.create!(
        portfolio: portfolio,
        vacancy: vacancy,
        skill_comparisons: [{ skill_label: 'System Design', result: 'match' }]
      )
      { portfolio: portfolio, skill: skill, vacancy: vacancy, report: report }
    end
  end

  it 'blocks an Assessor from Tenant B from exporting Tenant A portfolio data' do
    get "/api/v1/portfolios/#{tenant_a_records[:portfolio].id}/export", headers: headers_b

    expect(response).to have_http_status(:not_found)
  end

  it 'blocks an Assessor from Tenant B from reading Tenant A fit/gap reports' do
    portfolio_id = tenant_a_records[:portfolio].id
    vacancy_id = tenant_a_records[:vacancy].id

    get "/api/v1/portfolios/#{portfolio_id}/fitgap/#{vacancy_id}", headers: headers_b

    expect(response).to have_http_status(:not_found)
  end

  it 'blocks an Assessor from Tenant B from overriding Tenant A portfolio skill scores' do
    skill_id = tenant_a_records[:skill].id

    expect do
      post "/api/v1/portfolio_skills/#{skill_id}/override",
           params: { override: { override_level: 1, assessor_notes: 'Unauthorized cross-tenant edit' } },
           headers: headers_b
    end.not_to change(AssessorOverride, :count)

    expect(response).to have_http_status(:not_found)
  end

  it 'allows Tenant A Assessor to export their own portfolio' do
    get "/api/v1/portfolios/#{tenant_a_records[:portfolio].id}/export", headers: headers_a

    expect(response).to have_http_status(:ok)
  end
end