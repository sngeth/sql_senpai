require 'spec_helper'
require 'logger'

RSpec.describe SqlSenpai::Notifiers::LogNotifier do
  let(:notifier) { described_class.new }
  let(:violation) do
    SqlSenpai::Violation.new(
      sql: "SELECT * FROM users",
      type: :leftmost_prefix_violation,
      message: "Query doesn't use leftmost column",
      suggestion: "Add leftmost column",
      severity: severity,
      backtrace: ["app/models/user.rb:10"]
    )
  end
  let(:severity) { :high }

  describe '#notify' do
    let(:logger) { instance_double(Logger) }

    before do
      allow(notifier).to receive(:rails_logger).and_return(logger)
    end

    context 'with high severity' do
      let(:severity) { :high }

      it 'logs as warning' do
        expect(logger).to receive(:warn).with(/\[SqlSenpai\].*leftmost_prefix_violation/)
        notifier.notify(violation)
      end
    end

    context 'with medium severity' do
      let(:severity) { :medium }

      it 'logs as info' do
        expect(logger).to receive(:info).with(/\[SqlSenpai\].*leftmost_prefix_violation/)
        notifier.notify(violation)
      end
    end

    context 'with low severity' do
      let(:severity) { :low }

      it 'logs as debug' do
        expect(logger).to receive(:debug).with(/\[SqlSenpai\].*leftmost_prefix_violation/)
        notifier.notify(violation)
      end
    end

    it 'includes violation summary in log message' do
      expect(logger).to receive(:warn).with(/\[HIGH\] leftmost_prefix_violation/)
      notifier.notify(violation)
    end

    it 'includes SQL query in log message' do
      expect(logger).to receive(:warn).with(/SELECT \* FROM users/)
      notifier.notify(violation)
    end

    it 'includes location in log message' do
      expect(logger).to receive(:warn).with(/app\/models\/user\.rb:10/)
      notifier.notify(violation)
    end

    context 'without Rails logger' do
      before do
        allow(notifier).to receive(:rails_logger).and_return(nil)
      end

      it 'uses default logger' do
        # Test that default_logger method is called when rails_logger is nil
        expect(notifier).to receive(:default_logger).and_call_original
        notifier.notify(violation)
      end
    end
  end
end