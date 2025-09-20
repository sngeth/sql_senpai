module SqlSenpai
  module Notifiers
    class BaseNotifier
      def notify(violation)
        raise NotImplementedError, "Subclasses must implement #notify"
      end
    end
  end
end