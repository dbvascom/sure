require "test_helper"

class Settings::TimelineEventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
  end

  test "creates a family timeline event" do
    assert_difference "@user.family.timeline_events.count", 1 do
      post settings_timeline_events_path, params: {
        timeline_event: { title: "Moved office", occurred_on: "2022-02-15", description: "New headquarters" }
      }
    end

    assert_redirected_to settings_timeline_events_path
  end

  test "cannot edit another family's event" do
    event = families(:empty).timeline_events.create!(title: "Private event", occurred_on: Date.current)

    get edit_settings_timeline_event_path(event)

    assert_response :not_found
  end
end
