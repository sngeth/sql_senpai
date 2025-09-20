# Example RSpec integration for SQL Senpai
# Add this to your spec/spec_helper.rb or spec/rails_helper.rb

RSpec.configure do |config|
  # Reset violations before each test
  config.before(:each) do
    SqlSenpai.reset_violations
  end

  # Check for violations after each test (optional - can be too strict)
  config.after(:each) do |example|
    # Only check for violations in tests tagged with :check_index_violations
    if example.metadata[:check_index_violations]
      violations = SqlSenpai.violations

      if violations.any?
        high_severity_violations = violations.select(&:high_severity?)

        if high_severity_violations.any?
          violation_messages = high_severity_violations.map(&:summary).join("\n")
          raise "High severity index violations detected:\n#{violation_messages}"
        end
      end
    end
  end
end

# Helper methods for testing
module SqlSenpaiTestHelpers
  def expect_no_index_violations
    violations = SqlSenpai.violations
    expect(violations).to be_empty,
      "Expected no index violations, but found:\n#{violations.map(&:summary).join("\n")}"
  end

  def expect_index_violation(type)
    violations = SqlSenpai.violations
    matching_violations = violations.select { |v| v.type == type }
    expect(matching_violations).not_to be_empty,
      "Expected #{type} violation, but found: #{violations.map(&:type)}"
  end

  def track_index_violations(&block)
    SqlSenpai.track(&block)
  end
end

# Include helper methods in your tests
RSpec.configure do |config|
  config.include SqlSenpaiTestHelpers
end

# Example usage in tests:
=begin

describe UsersController, type: :controller do
  it "should not cause index violations when loading users", :check_index_violations do
    get :index
    expect(response).to be_successful
    # SqlSenpai will automatically check for violations due to the tag
  end

  it "tracks specific violations" do
    violations = track_index_violations do
      User.where(created_at: Date.today) # This might violate leftmost prefix
    end

    expect(violations).not_to be_empty
    expect_index_violation(:leftmost_prefix_violation)
  end
end

=end