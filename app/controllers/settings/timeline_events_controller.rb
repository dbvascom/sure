class Settings::TimelineEventsController < ApplicationController
  layout "settings"

  before_action :set_timeline_event, only: %i[edit update destroy]

  def index
    @timeline_events = Current.family.timeline_events.chronological
    @timeline_event = Current.family.timeline_events.new
  end

  def create
    @timeline_event = Current.family.timeline_events.new(timeline_event_params)

    if @timeline_event.save
      redirect_to settings_timeline_events_path, notice: t(".success")
    else
      @timeline_events = Current.family.timeline_events.chronological
      render :index, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @timeline_event.update(timeline_event_params)
      redirect_to settings_timeline_events_path, notice: t(".success")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @timeline_event.destroy!
    redirect_to settings_timeline_events_path, notice: t(".success")
  end

  private
    def set_timeline_event
      @timeline_event = Current.family.timeline_events.find(params[:id])
    end

    def timeline_event_params
      params.require(:timeline_event).permit(:title, :occurred_on, :description)
    end
end
