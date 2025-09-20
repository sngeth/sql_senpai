require 'spec_helper'

RSpec.describe SqlSenpai do
  describe '.configuration' do
    it 'returns a Configuration instance' do
      expect(described_class.configuration).to be_a(SqlSenpai::Configuration)
    end

    it 'returns the same instance on multiple calls' do
      config1 = described_class.configuration
      config2 = described_class.configuration
      expect(config1).to equal(config2)
    end
  end

  describe '.configure' do
    it 'yields the configuration object' do
      expect { |b| described_class.configure(&b) }.to yield_with_args(SqlSenpai::Configuration)
    end

    it 'allows setting configuration values' do
      described_class.configure do |config|
        config.enabled = false
        config.max_rows_threshold = 5000
      end

      expect(described_class.configuration.enabled).to be false
      expect(described_class.configuration.max_rows_threshold).to eq(5000)
    end
  end

  describe '.reset_violations' do
    before do
      described_class.add_violation(double('violation'))
    end

    it 'clears all violations' do
      expect(described_class.violations).not_to be_empty
      described_class.reset_violations
      expect(described_class.violations).to be_empty
    end
  end

  describe '.add_violation' do
    let(:violation) { double('violation') }

    it 'adds violation to the list' do
      described_class.reset_violations
      described_class.add_violation(violation)
      expect(described_class.violations).to include(violation)
    end

    it 'initializes violations array if nil' do
      described_class.violations = nil
      described_class.add_violation(violation)
      expect(described_class.violations).to eq([violation])
    end
  end

  describe '.notify_violation' do
    let(:sql) { "SELECT * FROM users" }
    let(:violations) do
      [{
        type: :test,
        message: "Test message",
        suggestion: "Test suggestion",
        severity: :high
      }]
    end
    let(:explain_data) { { table_scan: true } }

    context 'when enabled' do
      before do
        described_class.configuration.enabled = true
        described_class.configuration.notifiers = []
      end

      it 'creates and adds violations' do
        described_class.reset_violations
        described_class.notify_violation(sql, violations, explain_data)

        expect(described_class.violations.size).to eq(1)
        violation = described_class.violations.first
        expect(violation).to be_a(SqlSenpai::Violation)
        expect(violation.type).to eq(:test)
      end

      it 'notifies all configured notifiers' do
        notifier1 = double('notifier1')
        notifier2 = double('notifier2')
        described_class.configuration.notifiers = [notifier1, notifier2]

        expect(notifier1).to receive(:notify).with(kind_of(SqlSenpai::Violation))
        expect(notifier2).to receive(:notify).with(kind_of(SqlSenpai::Violation))

        described_class.notify_violation(sql, violations, explain_data)
      end
    end

    context 'when disabled' do
      before do
        described_class.configuration.enabled = false
      end

      it 'does not create violations' do
        described_class.reset_violations
        described_class.notify_violation(sql, violations, explain_data)
        expect(described_class.violations).to be_empty
      end
    end
  end

  describe '.track' do
    it 'resets violations before yielding' do
      described_class.add_violation(double('old_violation'))

      described_class.track do
        expect(described_class.violations).to be_empty
      end
    end

    it 'returns violations after block execution' do
      violation = double('violation')

      result = described_class.track do
        described_class.add_violation(violation)
      end

      expect(result).to eq([violation])
    end
  end

  describe '.analyze' do
    let(:sql) { "SELECT * FROM posts WHERE status = 'published'" }
    let(:connection) { ActiveRecord::Base.connection }

    before do
      allow(ActiveRecord::Base).to receive(:connection).and_return(connection)
    end

    it 'analyzes query and returns violations and suggestions' do
      result = described_class.analyze(sql, Post)

      expect(result).to have_key(:violations)
      expect(result).to have_key(:explain_data)
      expect(result).to have_key(:suggestions)
      expect(result[:violations]).to be_an(Array)
    end

    it 'extracts suggestions from violations' do
      result = described_class.analyze(sql, Post)

      if result[:violations].any?
        expect(result[:suggestions]).to be_an(Array)
        expect(result[:suggestions].compact).not_to be_empty
      end
    end
  end
end