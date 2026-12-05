# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Portfolios::Generator, 'AUD-03: Deterministic N10 Confidence Score Calculation', type: :service do
  let!(:org) do
    Organization.create!(
      name: 'Integrity Org',
      scheme: 'integrity-org',
      identifier: 'integrity-org',
      host: 'integrity.example.com'
    )
  end

  let!(:session) do
    Current.using(organization: org, tenant_id: org.id) do
      assessment = Assessment.create!(name: 'Fullstack Evaluation', time_limit_min: 45, created_by: 1)
      assessment.assessment_skills.create!(
        skill_id: 'SK-ENG-001',
        skill_label: 'React',
        l1_anchor: 'L1',
        l2_anchor: 'L2',
        l3_anchor: 'L3',
        l4_anchor: 'L4',
        l5_anchor: 'L5'
      )
      assessment.assessment_skills.create!(
        skill_id: 'SK-ENG-002',
        skill_label: 'Node.js',
        l1_anchor: 'L1',
        l2_anchor: 'L2',
        l3_anchor: 'L3',
        l4_anchor: 'L4',
        l5_anchor: 'L5'
      )
      assessment.assessment_skills.create!(
        skill_id: 'SK-ENG-004',
        skill_label: 'PostgreSQL',
        l1_anchor: 'L1',
        l2_anchor: 'L2',
        l3_anchor: 'L3',
        l4_anchor: 'L4',
        l5_anchor: 'L5'
      )

      sess = Session.create!(assessment: assessment, status: 'ended')

      sess.coverage_maps.create!(skill_id: 'SK-ENG-001', skill_label: 'React', state: 'initiated', probe_count: 1)
      sess.coverage_maps.create!(skill_id: 'SK-ENG-002', skill_label: 'Node.js', state: 'partial', probe_count: 2)
      sess.coverage_maps.create!(skill_id: 'SK-ENG-004', skill_label: 'PostgreSQL', state: 'covered', probe_count: 3)

      sess
    end
  end

  it 'computes confidence deterministically from CoverageMap rather than trusting raw LLM JSON' do
    hallucinated_llm_payload = {
      configured_skills: [
        {
          skill_id: 'SK-ENG-001',
          skill_label: 'React',
          level: 4,
          confidence: 'high',
          evidence: ['Mentioned useState once'],
          competency_summary: 'Brief mention of React.'
        },
        {
          skill_id: 'SK-ENG-002',
          skill_label: 'Node.js',
          level: 3,
          confidence: 'high',
          evidence: ['Built REST endpoints'],
          competency_summary: 'Moderate Node.js experience.'
        },
        {
          skill_id: 'SK-ENG-004',
          skill_label: 'PostgreSQL',
          level: 3,
          confidence: 'low',
          evidence: ['Explained indexing and EXPLAIN ANALYZE'],
          competency_summary: 'Deep database optimization knowledge.'
        }
      ],
      discovered_skills: []
    }.to_json

    fake_gemini = instance_double(Gemini::HttpClient, generate_content: hallucinated_llm_payload)

    portfolio = Current.using(organization: org, tenant_id: org.id) do
      described_class.new(session: session, gemini_client: fake_gemini).call
    end

    skills_by_label = portfolio.portfolio_skills.index_by(&:skill_label)

    expect(skills_by_label.fetch('React').ai_confidence).to eq('low')
    expect(skills_by_label.fetch('Node.js').ai_confidence).to eq('medium')
    expect(skills_by_label.fetch('PostgreSQL').ai_confidence).to eq('high')
  end
end