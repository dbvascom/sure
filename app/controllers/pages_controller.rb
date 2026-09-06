class PagesController < ApplicationController
  include Periodable

  # Per-widget dashboard layout guardrails. Deterministic defaults the masonry
  # packer reads; users may override a grow widget's height via presets.
  #   col_span:   "single" | "full" (full spans both columns in 2-col mode)
  #   grow:       true for charts that should fill an allotted height,
  #               false for content-sized widgets (tables, stat grids)
  #   min_height: floor in px
  DASHBOARD_SECTION_LAYOUTS = {
    "cashflow_sankey"    => { col_span: "full",   grow: false, min_height: 384, width_toggle: true },
    "cashflow_trend"     => { col_span: "full",   grow: false, min_height: 384, width_toggle: true },
    "yearly_cashflow"    => { col_span: "full",   grow: false, min_height: 384, width_toggle: true },
    "outflows_donut"     => { col_span: "single", grow: false, min_height: 0 },
    "investment_summary" => { col_span: "single", grow: false, min_height: 0, width_toggle: true },
    "net_worth_chart"    => { col_span: "single", grow: true,  min_height: 208, width_toggle: true },
    "balance_sheet"      => { col_span: "single", grow: false, min_height: 0, width_toggle: true }
  }.freeze

  # Selectable height presets (px) for grow widgets.
  DASHBOARD_HEIGHT_PRESETS = { "compact" => 208, "auto" => 288, "tall" => 416 }.freeze
  DEFAULT_HEIGHT_PRESET = "auto"

  skip_authentication only: %i[redis_configuration_error privacy terms]
  before_action :ensure_intro_guest!, only: :intro

  def dashboard
    if Current.user&.ui_layout_intro?
      redirect_to chats_path and return
    end

    @balance_sheet = Current.family.balance_sheet
    @investment_statement = Current.family.investment_statement
    @accounts = Current.user.accessible_accounts.visible.with_attached_logo

    family_currency = Current.family.currency

    # Use IncomeStatement for all cashflow data (now includes categorized trades)
    income_statement = Current.family.income_statement
    income_totals = income_statement.income_totals(period: @period)
    expense_totals = income_statement.expense_totals(period: @period)
    net_totals = income_statement.net_category_totals(period: @period)

    @cashflow_sankey_data = build_cashflow_sankey_data(net_totals, income_totals, expense_totals, family_currency)
    @outflows_data = build_outflows_donut_data(net_totals)
    set_cashflow_trend
    set_yearly_cashflow

    @dashboard_sections = build_dashboard_sections

    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.dashboard"), nil ] ]
  end

  def cashflow_trend
    set_cashflow_trend
    render partial: "pages/dashboard/cashflow_trend", locals: cashflow_trend_locals
  end

  def yearly_cashflow
    set_yearly_cashflow
    render partial: "pages/dashboard/yearly_cashflow", locals: yearly_cashflow_locals
  end

  def intro
    @breadcrumbs = [ [ t("breadcrumbs.home"), chats_path ], [ t("breadcrumbs.intro"), nil ] ]
  end

  def update_preferences
    if Current.user.update_dashboard_preferences(preferences_params)
      head :ok
    else
      head :unprocessable_entity
    end
  end

  def changelog
    @release_notes = github_provider.fetch_latest_release_notes

    # Fallback if no release notes are available
    if @release_notes.nil?
      @release_notes = {
        avatar: "https://github.com/we-promise.png",
        username: "we-promise",
        name: t("pages.release_notes_unavailable.name"),
        published_at: Date.current,
        body: t("pages.release_notes_unavailable.body_html")
      }
    end

    render layout: "settings"
  end

  def feedback
    render layout: "settings"
  end

  def redis_configuration_error
    render layout: "blank"
  end

  def privacy
    render layout: "blank"
  end

  def terms
    render layout: "blank"
  end

  private
    def preferences_params
      prefs = params.require(:preferences)
      {}.tap do |permitted|
        permitted["collapsed_sections"] = prefs[:collapsed_sections].to_unsafe_h if prefs[:collapsed_sections].respond_to?(:to_unsafe_h)
        permitted["section_order"] = prefs[:section_order] if prefs[:section_order].is_a?(Array)
        permitted["dashboard_section_layout"] = prefs[:dashboard_section_layout].to_unsafe_h if prefs[:dashboard_section_layout].respond_to?(:to_unsafe_h)
      end
    end

    def build_dashboard_sections
      all_sections = [
        {
          key: "cashflow_sankey",
          title: "pages.dashboard.cashflow_sankey.title",
          partial: "pages/dashboard/cashflow_sankey",
          layout: section_layout("cashflow_sankey"),
          locals: { sankey_data: @cashflow_sankey_data, period: @period },
          visible: @accounts.any?,
          collapsible: true
        },
        {
          key: "cashflow_trend",
          title: "pages.dashboard.cashflow_trend.title",
          partial: "pages/dashboard/cashflow_trend",
          layout: section_layout("cashflow_trend"),
          locals: cashflow_trend_locals,
          visible: @accounts.any?,
          collapsible: true
        },
        {
          key: "yearly_cashflow",
          title: "pages.dashboard.yearly_cashflow.title",
          partial: "pages/dashboard/yearly_cashflow",
          layout: section_layout("yearly_cashflow"),
          locals: yearly_cashflow_locals,
          visible: @accounts.any?,
          collapsible: true
        },
        {
          key: "outflows_donut",
          title: "pages.dashboard.outflows_donut.title",
          partial: "pages/dashboard/outflows_donut",
          layout: section_layout("outflows_donut"),
          locals: { outflows_data: @outflows_data, period: @period },
          visible: @accounts.any? && @outflows_data[:categories].present?,
          collapsible: true
        },
        {
          key: "investment_summary",
          title: "pages.dashboard.investment_summary.title",
          partial: "pages/dashboard/investment_summary",
          layout: section_layout("investment_summary"),
          locals: { investment_statement: @investment_statement, period: @period },
          visible: @accounts.any? && @investment_statement.investment_accounts.any?,
          collapsible: true
        },
        {
          key: "net_worth_chart",
          title: "pages.dashboard.net_worth_chart.title",
          partial: "pages/dashboard/net_worth_chart",
          layout: section_layout("net_worth_chart"),
          locals: { balance_sheet: @balance_sheet, period: @period },
          visible: @accounts.any?,
          collapsible: true
        },
        {
          key: "balance_sheet",
          title: "pages.dashboard.balance_sheet.title",
          partial: "pages/dashboard/balance_sheet",
          layout: section_layout("balance_sheet"),
          locals: { balance_sheet: @balance_sheet },
          visible: @accounts.any?,
          collapsible: true
        }
      ]

      # Order sections according to user preference
      section_order = Current.user.dashboard_section_order
      ordered_sections = section_order.map do |key|
        all_sections.find { |s| s[:key] == key }
      end.compact

      unless section_order.include?("cashflow_trend")
        sankey_index = ordered_sections.index { |section| section[:key] == "cashflow_sankey" }
        trend_section = all_sections.find { |section| section[:key] == "cashflow_trend" }
        ordered_sections.insert(sankey_index ? sankey_index + 1 : 0, trend_section)
      end


      unless section_order.include?("yearly_cashflow")
        trend_index = ordered_sections.index { |section| section[:key] == "cashflow_trend" }
        yearly_section = all_sections.find { |section| section[:key] == "yearly_cashflow" }
        ordered_sections.insert(trend_index ? trend_index + 1 : 0, yearly_section)
      end

      # Add any new sections that aren't in the saved order (future-proofing)
      all_sections.each do |section|
        ordered_sections << section unless ordered_sections.include?(section)
      end

      ordered_sections
    end

    # Resolves a section's layout guardrails, applying the user's height preset
    # override (falling back to the deterministic default) for grow widgets.
    def section_layout(key)
      base = DASHBOARD_SECTION_LAYOUTS.fetch(key, { col_span: "single", grow: false, min_height: 0, width_toggle: false })
      preset = Current.user.dashboard_section_height(key)
      preset = DEFAULT_HEIGHT_PRESET unless DASHBOARD_HEIGHT_PRESETS.key?(preset)

      col_span = base[:col_span]
      if base[:width_toggle]
        user_span = Current.user.dashboard_section_width(key)
        col_span = user_span if %w[single full].include?(user_span)
      end

      base.merge(col_span: col_span, height_preset: preset, height_px: DASHBOARD_HEIGHT_PRESETS.fetch(preset))
    end

    def github_provider
      Provider::Registry.get_provider(:github)
    end

    def set_cashflow_trend
      @trend_start_date = @period.start_date
      @trend_end_date = @period.end_date
      @trend_interval = params[:trend_interval].presence_in(%w[month quarter year]) || "month"
      @include_projected_loans = ActiveModel::Type::Boolean.new.cast(params[:include_projected_loans])
      @income_category_ids = valid_trend_category_ids(:income_category_ids)
      @expense_category_ids = valid_trend_category_ids(:expense_category_ids)
      @trend_categories = Current.family.categories.alphabetically_by_hierarchy
      @cashflow_trend_data = build_cashflow_trend_data
    end

    def cashflow_trend_locals
      {
        chart_data: @cashflow_trend_data,
        start_date: @trend_start_date,
        end_date: @trend_end_date,
        interval: @trend_interval,
        include_projected_loans: @include_projected_loans,
        categories: @trend_categories,
        income_category_ids: @income_category_ids,
        expense_category_ids: @expense_category_ids
      }
    end

    def parse_trend_date(key)
      Date.iso8601(params[key]) if params[key].present?
    rescue ArgumentError
      nil
    end

    def valid_trend_category_ids(key)
      requested = Array(params[key]).compact_blank
      Current.family.categories.where(id: requested).pluck(:id).map(&:to_s)
    end

    def set_yearly_cashflow
      @yearly_start_year = @period.start_date.year
      @yearly_end_year = @period.end_date.year
      @yearly_include_projected_loans = ActiveModel::Type::Boolean.new.cast(params[:yearly_include_projected_loans])
      @yearly_projections_available = @yearly_start_year != @yearly_end_year
      @yearly_show_projections = @yearly_projections_available && ActiveModel::Type::Boolean.new.cast(params[:yearly_show_projections])
      @yearly_projection_method = params[:yearly_projection_method].presence_in(%w[linear weighted custom]) || "weighted"
      @yearly_recency_decay = bounded_float_param(:yearly_recency_decay, default: 0.5, range: 0.05..1.0)
      @yearly_trend_damping = bounded_float_param(:yearly_trend_damping, default: 0.7, range: 0.0..0.95)
      @yearly_income_category_ids = valid_trend_category_ids(:yearly_income_category_ids)
      @yearly_expense_category_ids = valid_trend_category_ids(:yearly_expense_category_ids)
      @yearly_categories = Current.family.categories.alphabetically_by_hierarchy
      @yearly_cashflow_data = build_yearly_cashflow_data
    end

    def yearly_cashflow_locals
      {
        chart_data: @yearly_cashflow_data,
        start_date: @period.start_date,
        end_date: @period.end_date,
        start_year: @yearly_start_year,
        end_year: @yearly_end_year,
        include_projected_loans: @yearly_include_projected_loans,
        show_projections: @yearly_show_projections,
        projections_available: @yearly_projections_available,
        projection_method: @yearly_projection_method,
        recency_decay: @yearly_recency_decay,
        trend_damping: @yearly_trend_damping,
        categories: @yearly_categories,
        income_category_ids: @yearly_income_category_ids,
        expense_category_ids: @yearly_expense_category_ids
      }
    end

    def parse_year(key)
      Integer(params[key], 10) if params[key].present?
    rescue ArgumentError
      nil
    end

    def bounded_float_param(key, default:, range:)
      value = Float(params[key])
      range.cover?(value) ? value : default
    rescue ArgumentError, TypeError
      default
    end

    def build_yearly_cashflow_data
      bucket_ranges = (@yearly_start_year..@yearly_end_year).map { |year| Date.new(year, 1, 1)..Date.new(year, 12, 31) }
      income_scope = trend_transaction_scope(@yearly_income_category_ids)
      expense_scope = trend_transaction_scope(@yearly_expense_category_ids)
      statement = Current.family.income_statement(user: Current.user)
      projected = if @yearly_include_projected_loans
        Loan::PaymentProjection.new(Current.family).totals_for(bucket_ranges)
      else
        Array.new(bucket_ranges.size, 0)
      end

      actual_expenses = []
      points = bucket_ranges.each_with_index.map do |bucket_range, index|
        bucket_period = Period.custom(start_date: bucket_range.begin, end_date: bucket_range.end)
        income = statement.totals(transactions_scope: income_scope.in_period(bucket_period), date_range: bucket_range).income_money.amount
        expense = statement.totals(transactions_scope: expense_scope.in_period(bucket_period), date_range: bucket_range).expense_money.amount
        actual_expenses << expense
        loan_payments = projected[index]
        has_actual_data = income.nonzero? || expense.nonzero? || loan_payments.nonzero?

        {
          year: bucket_range.begin.year,
          income: income.to_f.round(2),
          expense: (expense + loan_payments).to_f.round(2),
          profit_loss: (income - expense - loan_payments).to_f.round(2),
          projected_loan_payments: loan_payments.to_f.round(2),
          projected: false,
          has_actual_data: has_actual_data
        }
      end

      if @yearly_show_projections
        projection_count = (bucket_ranges.size / 2.0).ceil
        future_ranges = (1..projection_count).map do |offset|
          year = @yearly_end_year + offset
          Date.new(year, 1, 1)..Date.new(year, 12, 31)
        end
        future_loans = if @yearly_include_projected_loans
          Loan::PaymentProjection.new(Current.family).totals_for(future_ranges)
        else
          Array.new(projection_count, 0)
        end
        active_points = points.select { |point| point[:has_actual_data] }
        projected_profit_loss = yearly_profit_loss_projection(
          active_points: active_points,
          projection_count: projection_count,
          income_scope: income_scope,
          expense_scope: expense_scope,
          statement: statement
        )
        return { points: active_points, currency: Current.family.currency, show_projections: true } if projected_profit_loss.empty?

        projected_income = linear_trend_projection(active_points.pluck(:income), projection_count)
        active_expenses = active_points.map { |point| point[:expense] - point[:projected_loan_payments] }
        projected_expense = linear_trend_projection(active_expenses, projection_count)

        future_ranges.each_with_index do |range, index|
          loan_payments = future_loans[index]
          income = projected_income[index]
          expense = projected_expense[index] + loan_payments
          points << {
            year: range.begin.year,
            income: income.to_f.round(2),
            expense: expense.to_f.round(2),
            profit_loss: (projected_profit_loss[index] - loan_payments).to_f.round(2),
            projected_loan_payments: loan_payments.to_f.round(2),
            projected: true,
            has_actual_data: true
          }
        end
      end

      points.select! { |point| point[:projected] || point[:has_actual_data] } if @yearly_show_projections
      { points: points, currency: Current.family.currency, show_projections: @yearly_show_projections }
    end

    def linear_trend_projection(values, count, floor_at_zero: true)
      numeric_values = values.map(&:to_f)
      return Array.new(count, numeric_values.first.to_f) if numeric_values.size < 2

      x_mean = (numeric_values.size - 1) / 2.0
      y_mean = numeric_values.sum / numeric_values.size
      denominator = numeric_values.each_index.sum { |index| (index - x_mean)**2 }
      slope = numeric_values.each_with_index.sum { |value, index| (index - x_mean) * (value - y_mean) } / denominator
      intercept = y_mean - slope * x_mean

      (0...count).map do |offset|
        value = intercept + slope * (numeric_values.size + offset)
        floor_at_zero ? [ value, 0 ].max : value
      end
    end

    def yearly_profit_loss_projection(active_points:, projection_count:, income_scope:, expense_scope:, statement:)
      if active_points.size >= 2
        years = active_points.pluck(:year)
        values = active_points.pluck(:profit_loss)
        prediction_years = (1..projection_count).map { |offset| @yearly_end_year + offset }
        return regression_predictions(years, values, prediction_years) if @yearly_projection_method == "linear"

        options = @yearly_projection_method == "custom" ?
          { recency_decay: @yearly_recency_decay, damping: @yearly_trend_damping } : {}
        return damped_trend_predictions(years, values, prediction_years, **options)
      end
      return [] unless active_points.one?

      range = Date.new(active_points.first[:year], 1, 1)..Date.new(active_points.first[:year], 12, 31)
      dates = [ income_scope, expense_scope ].flat_map do |scope|
        scope.in_period(Period.custom(start_date: range.begin, end_date: range.end)).pluck("entries.date")
      end.compact.map(&:to_date).uniq
      return [] if dates.empty? || (dates.max - dates.min).to_i < 30

      interval = (dates.max - dates.min).to_i < 90 ? :month : :quarter
      cursor = interval == :month ? dates.min.beginning_of_month : dates.min.beginning_of_quarter
      final_date = interval == :month ? dates.max.end_of_month : dates.max.end_of_quarter
      samples = []
      while cursor <= final_date
        bucket_end = interval == :month ? cursor.end_of_month : cursor.end_of_quarter
        bucket_range = cursor..bucket_end
        bucket_period = Period.custom(start_date: cursor, end_date: bucket_end)
        income = statement.totals(transactions_scope: income_scope.in_period(bucket_period), date_range: bucket_range).income_money.amount
        expense = statement.totals(transactions_scope: expense_scope.in_period(bucket_period), date_range: bucket_range).expense_money.amount
        samples << [ subannual_index(cursor, interval), income - expense ] if income.nonzero? || expense.nonzero?
        cursor = bucket_end + 1.day
      end
      return [] if samples.size < 2

      periods_per_year = interval == :month ? 12 : 4
      next_index = samples.last.first + 1
      predictions = regression_predictions(
        samples.pluck(0), samples.pluck(1), (next_index...(next_index + projection_count * periods_per_year)).to_a
      )
      predictions.each_slice(periods_per_year).map(&:sum)
    end

    # Fits a recency-weighted trend, then reduces its effect for every year into
    # the future.  This keeps an older outlier from dominating distant forecasts.
    def damped_trend_predictions(x_values, y_values, prediction_xs, recency_decay: 0.5, damping: 0.7)
      return [] if y_values.size < 2

      weights = y_values.each_index.map { |index| recency_decay**(y_values.size - index - 1) }
      weight_total = weights.sum
      x_mean = x_values.zip(weights).sum { |x, weight| x * weight } / weight_total
      y_mean = y_values.zip(weights).sum { |y, weight| y * weight } / weight_total
      denominator = x_values.zip(weights).sum { |x, weight| weight * (x - x_mean)**2 }
      return [] if denominator.zero?

      slope = x_values.zip(y_values, weights).sum do |x, y, weight|
        weight * (x - x_mean) * (y - y_mean)
      end / denominator
      last_x = x_values.last
      last_y = y_values.last

      prediction_xs.map do |prediction_x|
        periods_ahead = prediction_x - last_x
        damped_periods = (1..periods_ahead).sum { |period| damping**period }
        last_y + slope * damped_periods
      end
    end

    def subannual_index(date, interval)
      interval == :month ? date.year * 12 + date.month - 1 : date.year * 4 + date.quarter - 1
    end

    def regression_predictions(x_values, y_values, prediction_xs)
      return [] if y_values.size < 2

      x_mean = x_values.sum.to_f / x_values.size
      y_mean = y_values.sum.to_f / y_values.size
      denominator = x_values.sum { |value| (value - x_mean)**2 }
      return [] if denominator.zero?

      slope = x_values.zip(y_values).sum { |x, y| (x - x_mean) * (y - y_mean) } / denominator
      intercept = y_mean - slope * x_mean
      prediction_xs.map { |x| intercept + slope * x }
    end

    def build_cashflow_trend_data
      range = @trend_start_date..@trend_end_date
      interval = @trend_interval.to_sym
      income_scope = trend_transaction_scope(@income_category_ids)
      expense_scope = trend_transaction_scope(@expense_category_ids)
      statement = Current.family.income_statement(user: Current.user)

      bucket_ranges = trend_bucket_ranges(range, interval)
      projected_loan_payments = if @include_projected_loans
        Loan::PaymentProjection.new(Current.family).totals_for(bucket_ranges)
      else
        Array.new(bucket_ranges.size, 0)
      end

      points = bucket_ranges.each_with_index.map do |bucket_range, index|
        bucket_period = Period.custom(start_date: bucket_range.begin, end_date: bucket_range.end)
        income = statement.totals(transactions_scope: income_scope.in_period(bucket_period), date_range: bucket_range).income_money.amount
        expense = statement.totals(transactions_scope: expense_scope.in_period(bucket_period), date_range: bucket_range).expense_money.amount
        loan_payments = projected_loan_payments[index]

        {
          date: bucket_range.begin.iso8601,
          label: trend_bucket_label(bucket_range.begin, interval),
          income: income.to_f.round(2),
          expense: (expense + loan_payments).to_f.round(2),
          projected_loan_payments: loan_payments.to_f.round(2)
        }
      end

      events = Current.family.timeline_events.within(range).chronological.map do |event|
        { date: event.occurred_on.iso8601, title: event.title, description: event.description }
      end

      {
        points: points,
        events: events,
        currency: Current.family.currency,
        interval: interval.to_s,
        start_date: range.begin.iso8601,
        end_date: range.end.iso8601
      }
    end

    def trend_transaction_scope(category_ids)
      scope = Current.family.transactions.visible.excluding_pending
      return scope if category_ids.empty?

      child_ids = Current.family.categories.where(parent_id: category_ids).pluck(:id).map(&:to_s)
      scope.where(category_id: category_ids + child_ids)
    end

    def trend_bucket_ranges(range, interval)
      cursor = case interval
      when :month then range.begin.beginning_of_month
      when :quarter then range.begin.beginning_of_quarter
      else range.begin.beginning_of_year
      end

      buckets = []
      while cursor <= range.end
        bucket_end = case interval
        when :month then cursor.end_of_month
        when :quarter then cursor.end_of_quarter
        else cursor.end_of_year
        end
        buckets << ([ cursor, range.begin ].max..[ bucket_end, range.end ].min)
        cursor = bucket_end + 1.day
      end
      buckets
    end

    def trend_bucket_label(date, interval)
      case interval
      when :month then date.strftime("%b %Y")
      when :quarter then "Q#{((date.month - 1) / 3) + 1} #{date.year}"
      else date.year.to_s
      end
    end

    def build_cashflow_sankey_data(net_totals, income_totals, expense_totals, currency)
      nodes = []
      links = []
      node_indices = {}

      add_node = ->(unique_key, display_name, value, percentage, color) {
        node_indices[unique_key] ||= begin
          nodes << { id: unique_key, name: display_name, value: value.to_f.round(2), percentage: percentage.to_f.round(1), color: color }
          nodes.size - 1
        end
      }

      total_income = net_totals.total_net_income.to_f.round(2)
      total_expense = net_totals.total_net_expense.to_f.round(2)

      # Central Cash Flow node
      cash_flow_idx = add_node.call("cash_flow_node", "Cash Flow", total_income, 100.0, "var(--color-success)")

      # Build netted subcategory data from raw totals
      net_subcategories_by_parent = build_net_subcategories(expense_totals, income_totals)

      # Process net income categories (flow: subcategory -> parent -> cash_flow)
      process_net_category_nodes(
        categories: net_totals.net_income_categories,
        total: total_income,
        prefix: "income",
        net_subcategories_by_parent: net_subcategories_by_parent,
        add_node: add_node,
        links: links,
        cash_flow_idx: cash_flow_idx,
        flow_direction: :inbound
      )

      # Process net expense categories (flow: cash_flow -> parent -> subcategory)
      process_net_category_nodes(
        categories: net_totals.net_expense_categories,
        total: total_expense,
        prefix: "expense",
        net_subcategories_by_parent: net_subcategories_by_parent,
        add_node: add_node,
        links: links,
        cash_flow_idx: cash_flow_idx,
        flow_direction: :outbound
      )

      # Surplus/Deficit
      net = (total_income - total_expense).round(2)
      if net.positive?
        percentage = total_income.zero? ? 0 : (net / total_income * 100).round(1)
        idx = add_node.call("surplus_node", "Surplus", net, percentage, "var(--color-success)")
        links << { source: cash_flow_idx, target: idx, value: net, color: "var(--color-success)", percentage: percentage }
      end

      { nodes: nodes, links: links, currency_symbol: Money::Currency.new(currency).symbol }
    end

    # Nets subcategory expense and income totals, grouped by parent_id.
    # Returns { parent_id => [ { category:, total: net_amount }, ... ] }
    # Only includes subcategories with positive net (same direction as parent).
    def build_net_subcategories(expense_totals, income_totals)
      expense_subs = expense_totals.category_totals
        .select { |ct| ct.category.parent_id.present? }
        .index_by { |ct| ct.category.id }

      income_subs = income_totals.category_totals
        .select { |ct| ct.category.parent_id.present? }
        .index_by { |ct| ct.category.id }

      all_sub_ids = (expense_subs.keys + income_subs.keys).uniq
      result = {}

      all_sub_ids.each do |sub_id|
        exp_ct = expense_subs[sub_id]
        inc_ct = income_subs[sub_id]
        exp_total = exp_ct&.total || 0
        inc_total = inc_ct&.total || 0
        net = exp_total - inc_total
        category = exp_ct&.category || inc_ct&.category

        next if net.zero?

        parent_id = category.parent_id
        result[parent_id] ||= []
        result[parent_id] << { category: category, total: net.abs, net_direction: net > 0 ? :expense : :income }
      end

      result
    end

    # Builds sankey nodes/links for net categories with subcategory hierarchy.
    # Subcategories matching the parent's flow direction are shown as children.
    # Subcategories with opposite net direction appear on the OTHER side of the
    # sankey (handled when the other side calls this method).
    #
    # flow_direction: :inbound  (subcategory -> parent -> cash_flow) for income
    #                 :outbound (cash_flow -> parent -> subcategory) for expenses
    def process_net_category_nodes(categories:, total:, prefix:, net_subcategories_by_parent:, add_node:, links:, cash_flow_idx:, flow_direction:)
      matching_direction = flow_direction == :inbound ? :income : :expense

      categories.each do |ct|
        val = ct.total.to_f.round(2)
        next if val.zero?

        percentage = total.zero? ? 0 : (val / total * 100).round(1)
        color = ct.category.color.presence || Category::UNCATEGORIZED_COLOR
        node_key = "#{prefix}_#{ct.category.id || ct.category.name}"

        all_subs = ct.category.id ? (net_subcategories_by_parent[ct.category.id] || []) : []
        same_side_subs = all_subs.select { |s| s[:net_direction] == matching_direction }

        # Also check if any subcategory has opposite direction — those will be
        # rendered by the OTHER side's call to this method, linked to cash_flow
        # directly (they appear as independent nodes on the opposite side).
        opposite_subs = all_subs.select { |s| s[:net_direction] != matching_direction }

        if same_side_subs.any?
          parent_idx = add_node.call(node_key, ct.category.name, val, percentage, color)

          if flow_direction == :inbound
            links << { source: parent_idx, target: cash_flow_idx, value: val, color: color, percentage: percentage }
          else
            links << { source: cash_flow_idx, target: parent_idx, value: val, color: color, percentage: percentage }
          end

          same_side_subs.each do |sub|
            sub_val = sub[:total].to_f.round(2)
            sub_pct = val.zero? ? 0 : (sub_val / val * 100).round(1)
            sub_color = sub[:category].color.presence || color
            sub_key = "#{prefix}_sub_#{sub[:category].id}"
            sub_idx = add_node.call(sub_key, sub[:category].name, sub_val, sub_pct, sub_color)

            if flow_direction == :inbound
              links << { source: sub_idx, target: parent_idx, value: sub_val, color: sub_color, percentage: sub_pct }
            else
              links << { source: parent_idx, target: sub_idx, value: sub_val, color: sub_color, percentage: sub_pct }
            end
          end
        else
          idx = add_node.call(node_key, ct.category.name, val, percentage, color)

          if flow_direction == :inbound
            links << { source: idx, target: cash_flow_idx, value: val, color: color, percentage: percentage }
          else
            links << { source: cash_flow_idx, target: idx, value: val, color: color, percentage: percentage }
          end
        end

        # Render opposite-direction subcategories as standalone nodes on this side,
        # linked directly to cash_flow. They represent subcategory surplus/deficit
        # that goes against the parent's overall direction.
        opposite_prefix = flow_direction == :inbound ? "expense" : "income"
        opposite_subs.each do |sub|
          sub_val = sub[:total].to_f.round(2)
          sub_pct = total.zero? ? 0 : (sub_val / total * 100).round(1)
          sub_color = sub[:category].color.presence || color
          sub_key = "#{opposite_prefix}_sub_#{sub[:category].id}"
          sub_idx = add_node.call(sub_key, sub[:category].name, sub_val, sub_pct, sub_color)

          # Opposite direction: if parent is outbound (expense), this sub is inbound (income)
          if flow_direction == :inbound
            links << { source: cash_flow_idx, target: sub_idx, value: sub_val, color: sub_color, percentage: sub_pct }
          else
            links << { source: sub_idx, target: cash_flow_idx, value: sub_val, color: sub_color, percentage: sub_pct }
          end
        end
      end
    end

    def build_outflows_donut_data(net_totals)
      currency_symbol = Money::Currency.new(net_totals.currency).symbol
      total = net_totals.total_net_expense

      categories = net_totals.net_expense_categories
        .reject { |ct| ct.total.zero? }
        .sort_by { |ct| -ct.total }
        .map do |ct|
          {
            id: ct.category.id,
            name: ct.category.name,
            amount: ct.total.to_f.round(2),
            currency: ct.currency,
            percentage: ct.weight.round(1),
            color: ct.category.color.presence || Category::UNCATEGORIZED_COLOR,
            icon: ct.category.lucide_icon,
            clickable: !ct.category.other_investments?
          }
        end

      { categories: categories, total: total.to_f.round(2), currency: net_totals.currency, currency_symbol: currency_symbol }
    end

    def ensure_intro_guest!
      return if Current.user&.guest?

      redirect_to root_path, alert: t("pages.intro.not_authorized", default: "Intro is only available to guest users.")
    end
end
