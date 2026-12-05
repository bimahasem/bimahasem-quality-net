#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'open3'

event_path = ENV['GITHUB_EVENT_PATH']
if event_path.nil? || !File.exist?(event_path)
  puts 'No GITHUB_EVENT_PATH found; skipping PR gate.'
  exit 0
end

event = JSON.parse(File.read(event_path))
pr = event['pull_request']
if pr.nil?
  puts 'Not a pull_request event; skipping PR gate.'
  exit 0
end

title = pr['title'].to_s.strip
raw_body = pr['body'].to_s
clean_body = raw_body.gsub(/<!--.*?-->/m, '').strip

failures = []

if title.length < 10 || title.match?(/\A(wip|draft|test|update)\b/i)
  failures << "PR title must be descriptive (at least 10 chars, not a WIP/placeholder): '#{title}'"
end

def extract_section(text, heading_regex)
  lines = text.lines
  in_section = false
  collected = []

  lines.each do |line|
    if line.match?(/\A##\s+/)
      break if in_section

      in_section = true if line.match?(heading_regex)
      next
    end
    collected << line if in_section
  end

  collected.join.strip
end

placeholder_pattern = /\A(tbd|todo|n\/a|none|nothing|-|\.)*\z/i

spec_section = extract_section(clean_body, /Linked Spec|Spec \/ PRD/i)
if spec_section.empty? || spec_section.match?(placeholder_pattern)
  failures << "Missing '## Linked Spec / PRD' input (must reference a PRD, spec, or audit finding)."
end

ac_section = extract_section(clean_body, /Acceptance Criteria/i)
if ac_section.empty? || ac_section.match?(placeholder_pattern)
  failures << "Missing '## Acceptance Criteria' section."
elsif !ac_section.match?(/\b(given|when|then)\b/i)
  failures << "'## Acceptance Criteria' must include verifiable Given / When / Then criteria."
end

plan_section = extract_section(clean_body, /Solution.*Design Plan|Design Plan/i)
if plan_section.length < 20 || plan_section.match?(placeholder_pattern)
  failures << "Missing or too brief '## Solution & Design Plan' (minimum 20 characters explaining the approach)."
end

base_sha = pr.dig('base', 'sha')
head_sha = pr.dig('head', 'sha')

if base_sha && head_sha
  stdout, status = Open3.capture2('git', 'diff', '--name-only', "#{base_sha}...#{head_sha}")
  if status.success?
    changed_files = stdout.lines.map(&:strip).reject(&:empty?)
    code_changed = changed_files.any? do |f|
      f.start_with?('api/app/', 'api/config/routes.rb', 'api/db/migrate/', 'web/src/') &&
        !f.match?(/\.(test|spec)\.(ts|tsx|js|jsx)\z/)
    end

    tests_changed = changed_files.any? do |f|
      f.start_with?('api/spec/') || f.match?(/\.(test|spec)\.(ts|tsx|js|jsx)\z/)
    end

    if code_changed && !tests_changed
      failures << 'Production code changed without adding or updating any test files (api/spec/ or web/src/*.test.*).'
    end
  end
end

puts '=== Definition of Ready & Quality Gate Report ==='
if failures.empty?
  puts 'STATUS: PASSED — All required inputs (Spec, Acceptance Criteria, Design Plan, Tests) are present.'
  exit 0
else
  puts 'STATUS: BLOCKED — PR cannot proceed until the following gate checks pass:'
  failures.each_with_index do |msg, idx|
    puts "  #{idx + 1}. #{msg}"
  end
  exit 1
end