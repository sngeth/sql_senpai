require 'spec_helper'

RSpec.describe SqlSenpai::Configuration do
  let(:config) { described_class.new }

  describe 'default values' do
    it 'sets enabled to true by default' do
      expect(config.enabled).to be true
    end

    it 'sets raise_on_violation to false by default' do
      expect(config.raise_on_violation).to be false
    end

    it 'sets log_violations to true' do
      expect(config.log_violations).to be true
    end

    it 'sets console_output to true by default' do
      expect(config.console_output).to be true
    end

    it 'sets max_rows_threshold to 10,000' do
      expect(config.max_rows_threshold).to eq(10_000)
    end

    it 'sets exclude_small_tables to true' do
      expect(config.exclude_small_tables).to be true
    end

    it 'sets small_table_threshold to 100' do
      expect(config.small_table_threshold).to eq(100)
    end

    it 'includes default ignored patterns' do
      expect(config.ignored_patterns).to include(/SELECT 1/i)
      expect(config.ignored_patterns).to include(/SHOW TABLES/i)
      expect(config.ignored_patterns).to include(/SELECT \* FROM schema_migrations/i)
    end
  end

  describe 'notifiers' do
    context 'with default configuration' do
      it 'includes console and log notifiers' do
        expect(config.notifiers.size).to eq(2)
        expect(config.notifiers.map(&:class)).to include(
          SqlSenpai::Notifiers::ConsoleNotifier,
          SqlSenpai::Notifiers::LogNotifier
        )
      end
    end

    context 'when raise_on_violation is true' do
      before do
        config.raise_on_violation = true
      end

      it 'includes exception notifier' do
        notifiers = config.send(:default_notifiers)
        expect(notifiers.map(&:class)).to include(SqlSenpai::Notifiers::ExceptionNotifier)
      end
    end

    context 'when console_output is false' do
      before do
        config.console_output = false
      end

      it 'excludes console notifier' do
        notifiers = config.send(:default_notifiers)
        expect(notifiers.map(&:class)).not_to include(SqlSenpai::Notifiers::ConsoleNotifier)
      end
    end

    context 'when log_violations is false' do
      before do
        config.log_violations = false
      end

      it 'excludes log notifier' do
        notifiers = config.send(:default_notifiers)
        expect(notifiers.map(&:class)).not_to include(SqlSenpai::Notifiers::LogNotifier)
      end
    end
  end

  describe 'attribute accessors' do
    it 'allows setting and getting configuration values' do
      config.enabled = false
      expect(config.enabled).to be false

      config.max_rows_threshold = 5000
      expect(config.max_rows_threshold).to eq(5000)

      config.ignored_patterns = [/TEST/]
      expect(config.ignored_patterns).to eq([/TEST/])
    end
  end
end