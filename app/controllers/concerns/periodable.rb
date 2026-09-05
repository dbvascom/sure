module Periodable
  extend ActiveSupport::Concern

  included do
    before_action :set_period
  end

  private
    def set_period
      if params[:period] == "custom"
        @period = custom_period_from_params
        return
      elsif params[:period].present?
        period_key = params[:period]
        Current.user&.update!(default_period: period_key) if Period.valid_key?(period_key)
      else
        period_key = Current.user&.default_period
      end

      @period = if period_key == "current_month"
        Period.current_month_for(Current.family)
      elsif period_key == "last_month"
        Period.last_month_for(Current.family)
      else
        Period.from_key(period_key)
      end
    rescue Period::InvalidKeyError
      @period = Period.last_30_days
    end

    def custom_period_from_params
      start_date = Date.iso8601(params.require(:start_date))
      end_date = Date.iso8601(params.require(:end_date))
      start_date, end_date = end_date, start_date if start_date > end_date

      Period.custom(start_date: start_date, end_date: end_date)
    rescue ArgumentError, ActionController::ParameterMissing
      raise Period::InvalidKeyError, "Invalid custom period"
    end
end
