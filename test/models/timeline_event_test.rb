require "test_helper"

class TimelineEventTest < ActiveSupport::TestCase
  test "requires a title and date" do
    event = TimelineEvent.new(family: families(:dylan_family))

    assert_not event.valid?
    assert event.errors.of_kind?(:title, :blank)
    assert event.errors.of_kind?(:occurred_on, :blank)
  end
end
