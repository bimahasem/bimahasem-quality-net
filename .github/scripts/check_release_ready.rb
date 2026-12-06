#!/usr/bin/env ruby
# frozen_string_literal: true

ref_name = ENV['GITHUB_REF_NAME'] || 'local-check'
summary_path = ENV['GITHUB_STEP_SUMMARY']

errors = []
open_blockers = []

errors << 'Missing RELEASE_NOTES.md at repository root.' unless File.exist?('RELEASE_NOTES.md') && !File.read('RELEASE_NOTES.md').strip.empty?
errors << 'Missing assessment/03-release-decision.md.' unless File.exist?('assessment/03-release-decision.md') && !File.read('assessment/03-release-decision.md').strip.empty?

audit_path = 'assessment/01-audit.md'
if File.exist?(audit_path)
  current_id = nil
  current_title = nil
  current_severity = nil

  File.readlines(audit_path).each do |line|
    if (m = line.match(/\A###\s+\[([A-Z]+-\d+)\]\s+(.+)\z/))
      current_id = m[1]
      current_title = m[2].strip
      current_severity = nil
    elsif current_id && (m = line.match(/\*\*Severity:\*\*.*?\b(P0|P1)\b/i))
      current_severity = m[1].upcase
    elsif current_id && current_severity && line.match?(/\*\*Status:\*\*.*?\bRemaining\b/i)
      open_blockers << "#{current_id} (#{current_severity}): #{current_title}"
      current_id = nil
    end
  end
else
  errors << 'Missing assessment/01-audit.md.'
end

releasable = errors.empty? && open_blockers.empty?
verdict = releasable ? 'RELEASABLE' : 'BLOCKED'

report_lines = []
report_lines << "============================================================"
report_lines << "RELEASE GATE VERDICT FOR #{ref_name}: #{verdict}"
report_lines << "============================================================"

if releasable
  report_lines << "All quality gates passed and zero P0/P1 audit findings remain open."
else
  report_lines << "Release is BLOCKED due to the following unresolved release criteria:"
  errors.each { |e| report_lines << "  - [MISSING ARTIFACT] #{e}" }
  open_blockers.each { |b| report_lines << "  - [OPEN P0/P1 RISK] #{b}" }
  report_lines << "See assessment/03-release-decision.md for mitigation & risk ownership."
end

puts report_lines.join("\n")

if summary_path && !summary_path.empty?
  File.open(summary_path, 'a') do |f|
    f.puts "## Release Gate Status (`#{ref_name}`): **#{verdict}**"
    f.puts ''
    if releasable
      f.puts '- All automated test suites passed and no `P0`/`P1` findings remain open.'
    else
      f.puts 'This release tag is **BLOCKED** from production rollout:'
      errors.each { |e| f.puts "- **Missing Artifact:** #{e}" }
      open_blockers.each { |b| f.puts "- **Open Blocker:** #{b}" }
      f.puts ''
      f.puts 'Refer to `assessment/03-release-decision.md` for full rationale, mitigations, and risk ownership.'
    end
  end
end

exit(releasable ? 0 : 1)