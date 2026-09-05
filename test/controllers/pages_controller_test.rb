require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @intro_user = users(:intro_user)
    @family = @user.family
  end

  test "dashboard" do
    get root_path
    assert_response :ok
  end

  test "dashboard accepts a custom date range" do
    create_transaction(account: @family.accounts.first, amount: -1_000, date: Date.new(2025, 1, 15))
    create_transaction(account: @family.accounts.first, amount: 500, date: Date.new(2025, 2, 10))

    get root_path, params: { period: "custom", start_date: "2025-01-10", end_date: "2025-02-20" }

    assert_response :ok
    assert_select "input[name='start_date'][value='2025-01-10']"
    assert_select "input[name='end_date'][value='2025-02-20']"
    assert_select "[data-sankey-chart-start-date-value='2025-01-10']"
    assert_select "[data-sankey-chart-end-date-value='2025-02-20']"
  end

  test "dashboard normalizes a reversed custom date range" do
    get root_path, params: { period: "custom", start_date: "2025-02-20", end_date: "2025-01-10" }

    assert_response :ok
    assert_select "input[name='start_date'][value='2025-01-10']"
    assert_select "input[name='end_date'][value='2025-02-20']"
  end

  test "dashboard renders independently filtered income and spending chart" do
    event = @family.timeline_events.create!(title: "Moved office", occurred_on: Date.new(2025, 2, 15))

    get root_path, params: { trend_start_date: "2025-01-01", trend_end_date: "2025-12-31", trend_interval: "quarter" }

    assert_response :ok
    assert_select "turbo-frame#cashflow_trend"
    chart = css_select("[data-controller='cashflow-trend-chart']").first
    data = JSON.parse(chart["data-cashflow-trend-chart-data-value"])
    assert_equal "quarter", data.fetch("interval")
    assert_select "select[name='trend_interval'] option[value='quarter'][selected]"
    assert_equal event.title, data.fetch("events").first.fetch("title")
  end

  test "cashflow trend endpoint applies its date range to each bucket" do
    create_transaction(account: @family.accounts.first, amount: -10_000, date: Date.new(2025, 1, 15))
    create_transaction(account: @family.accounts.first, amount: -30_000, date: Date.new(2025, 2, 15))

    get dashboard_cashflow_trend_path, params: { trend_start_date: "2025-01-01", trend_end_date: "2025-03-31" }

    assert_response :ok
    chart = css_select("[data-controller='cashflow-trend-chart']").first
    points = JSON.parse(chart["data-cashflow-trend-chart-data-value"]).fetch("points")
    january = points.find { |point| point.fetch("label") == "Jan 2025" }
    february = points.find { |point| point.fetch("label") == "Feb 2025" }
    march = points.find { |point| point.fetch("label") == "Mar 2025" }

    assert_operator february.fetch("income"), :>, january.fetch("income")
    assert_equal 0.0, march.fetch("income")
  end

  test "cashflow trend endpoint includes events in the selected range" do
    @family.timeline_events.create!(title: "Moved office", occurred_on: Date.new(2022, 2, 15))

    get dashboard_cashflow_trend_path, params: { trend_start_date: "2022-01-01", trend_end_date: "2022-12-31" }

    assert_response :ok
    chart = css_select("[data-controller='cashflow-trend-chart']").first
    events = JSON.parse(chart["data-cashflow-trend-chart-data-value"]).fetch("events")
    assert_equal [ "Moved office" ], events.pluck("title")
  end

  test "cashflow trend can add projected loan payments to spending" do
    start_date = Date.current.next_month.beginning_of_month
    end_date = start_date.end_of_month

    get dashboard_cashflow_trend_path, params: {
      trend_start_date: start_date.iso8601,
      trend_end_date: end_date.iso8601,
      include_projected_loans: "1"
    }

    assert_response :ok
    chart = css_select("[data-controller='cashflow-trend-chart']").first
    point = JSON.parse(chart["data-cashflow-trend-chart-data-value"]).fetch("points").first
    assert_operator point.fetch("projected_loan_payments"), :>, 0
    assert_operator point.fetch("expense"), :>=, point.fetch("projected_loan_payments")
    assert_select "input[name='include_projected_loans'][value='1'][checked]"
  end

  test "dashboard renders an independent yearly income and spending bar chart" do
    get root_path, params: { yearly_start_year: "2022", yearly_end_year: "2025" }

    assert_response :ok
    assert_select "turbo-frame#yearly_cashflow"
    assert_select "input[name='yearly_start_year'][value='2022']"
    assert_select "input[name='yearly_end_year'][value='2025']"
    chart = css_select("[data-controller='yearly-cashflow-chart']").first
    data = JSON.parse(chart["data-yearly-cashflow-chart-data-value"])
    assert_equal [ 2022, 2023, 2024, 2025 ], data.fetch("points").pluck("year")
    data.fetch("points").each do |point|
      assert_equal point.fetch("income") - point.fetch("expense"), point.fetch("profit_loss")
    end
    assert_select "section[data-section-key='yearly_cashflow'] [data-action='click->cashflow-expand#open']"
    assert_select "dialog#yearly-cashflow-expanded-dialog"
  end

  test "yearly cashflow normalizes reversed years and supports projected loans" do
    get dashboard_yearly_cashflow_path, params: {
      yearly_start_year: "2025",
      yearly_end_year: "2022",
      yearly_include_projected_loans: "1"
    }

    assert_response :ok
    chart = css_select("[data-controller='yearly-cashflow-chart']").first
    points = JSON.parse(chart["data-yearly-cashflow-chart-data-value"]).fetch("points")
    assert_equal [ 2022, 2023, 2024, 2025 ], points.pluck("year")
    assert_select "input[name='yearly_include_projected_loans'][value='1'][checked]"
  end

  test "yearly cashflow projects half the selected year count rounded up" do
    create_transaction(account: @family.accounts.first, amount: -20_000, date: Date.new(2021, 2, 15))
    create_transaction(account: @family.accounts.first, amount: -10_000, date: Date.new(2026, 2, 15))

    get dashboard_yearly_cashflow_path, params: {
      yearly_start_year: "2021",
      yearly_end_year: "2026",
      yearly_show_projections: "1",
      yearly_include_projected_loans: "1"
    }

    assert_response :ok
    chart = css_select("[data-controller='yearly-cashflow-chart']").first
    points = JSON.parse(chart["data-yearly-cashflow-chart-data-value"]).fetch("points")
    assert_equal [ 2021, 2026 ], points.reject { |point| point.fetch("projected") }.pluck("year")
    projected_points = points.select { |point| point.fetch("projected") }
    assert_equal [ 2027, 2028, 2029 ], projected_points.pluck("year")
    assert projected_points.any? { |point| point.fetch("projected_loan_payments").positive? }
    points.reject { |point| point.fetch("projected") }.each do |point|
      assert_in_delta point.fetch("income") - point.fetch("expense"), point.fetch("profit_loss"), 0.02
    end
    assert projected_points.any? { |point| !point.fetch("profit_loss").zero? }
    assert_select "input[name='yearly_show_projections'][value='1'][checked]"
    assert_select "form[data-controller='auto-submit-form'] input[data-auto-submit-form-target='auto'][name='yearly_show_projections']"
    assert_select "[inert][aria-disabled='true']", minimum: 2

    get dashboard_yearly_cashflow_path, params: {
      yearly_start_year: "2021",
      yearly_end_year: "2026",
      yearly_show_projections: "1",
      yearly_include_projected_loans: "0"
    }
    chart_without_loans = css_select("[data-controller='yearly-cashflow-chart']").first
    points_without_loans = JSON.parse(chart_without_loans["data-yearly-cashflow-chart-data-value"]).fetch("points")
    refute_equal projected_points.pluck("profit_loss"), points_without_loans.select { |point| point.fetch("projected") }.pluck("profit_loss")
  end

  test "yearly cashflow uses a quarterly trend when only one populated year is available" do
    create_transaction(account: @family.accounts.first, amount: -1_000, date: Date.new(2025, 1, 15))
    create_transaction(account: @family.accounts.first, amount: -2_000, date: Date.new(2025, 7, 15))

    get dashboard_yearly_cashflow_path, params: {
      yearly_start_year: "2025",
      yearly_end_year: "2025",
      yearly_show_projections: "1"
    }

    chart = css_select("[data-controller='yearly-cashflow-chart']").first
    points = JSON.parse(chart["data-yearly-cashflow-chart-data-value"]).fetch("points")
    assert_equal [ 2026 ], points.select { |point| point.fetch("projected") }.pluck("year")
    assert points.last.fetch("profit_loss").nonzero?
  end

  test "yearly cashflow does not project from less than one month of data" do
    create_transaction(account: @family.accounts.first, amount: -1_000, date: Date.new(2024, 1, 10))
    create_transaction(account: @family.accounts.first, amount: -1_500, date: Date.new(2024, 1, 20))

    get dashboard_yearly_cashflow_path, params: {
      yearly_start_year: "2024",
      yearly_end_year: "2024",
      yearly_show_projections: "1"
    }

    chart = css_select("[data-controller='yearly-cashflow-chart']").first
    points = JSON.parse(chart["data-yearly-cashflow-chart-data-value"]).fetch("points")
    assert_empty points.select { |point| point.fetch("projected") }
  end

  test "update_preferences persists dashboard section layout height" do
    patch "/dashboard/preferences", params: {
      preferences: { dashboard_section_layout: { net_worth_chart: { height: "compact" } } }
    }, as: :json

    assert_response :ok
    assert_equal "compact", @user.reload.dashboard_section_height("net_worth_chart")
  end

  test "update_preferences persists dashboard section width" do
    patch "/dashboard/preferences", params: {
      preferences: { dashboard_section_layout: { cashflow_sankey: { col_span: "single" } } }
    }, as: :json

    assert_response :ok
    assert_equal "single", @user.reload.dashboard_section_width("cashflow_sankey")
  end

  test "update_preferences ignores malformed dashboard_section_layout without erroring" do
    previous_height = @user.reload.dashboard_section_height("net_worth_chart")

    patch "/dashboard/preferences", params: {
      preferences: { dashboard_section_layout: "not-a-hash" }
    }, as: :json

    assert_response :ok
    assert_equal previous_height, @user.reload.dashboard_section_height("net_worth_chart")
  end

  test "dashboard memoizes income statement period totals while rendering" do
    income_statement = IncomeStatement.new(@family)
    IncomeStatement.stubs(:new).returns(income_statement)

    fake_expense_period_total = IncomeStatement::PeriodTotal.new(
      classification: "expense",
      total: 0,
      currency: @family.currency,
      category_totals: []
    )

    fake_income_period_total = IncomeStatement::PeriodTotal.new(
      classification: "income",
      total: 0,
      currency: @family.currency,
      category_totals: []
    )

    income_statement.expects(:build_period_total)
      .with(classification: "expense", period: kind_of(Period))
      .once
      .returns(fake_expense_period_total)

    income_statement.expects(:build_period_total)
      .with(classification: "income", period: kind_of(Period))
      .once
      .returns(fake_income_period_total)

    get root_path

    assert_response :ok
  end

  test "intro page requires guest role" do
    get intro_path

    assert_redirected_to root_path
    assert_equal "Intro is only available to guest users.", flash[:alert]
  end

  test "intro page is accessible for guest users" do
    sign_in @intro_user

    get intro_path

    assert_response :ok
  end

  test "dashboard renders sankey chart with subcategories" do
    # Create parent category with subcategory
    parent_category = @family.categories.create!(name: "Shopping", color: "#FF5733")
    subcategory = @family.categories.create!(name: "Groceries", parent: parent_category, color: "#33FF57")

    # Create transactions using helper
    create_transaction(account: @family.accounts.first, name: "General shopping", amount: 100, category: parent_category)
    create_transaction(account: @family.accounts.first, name: "Grocery store", amount: 50, category: subcategory)

    get root_path
    assert_response :ok
    assert_select "[data-controller='sankey-chart']"
  end

  test "dashboard renders sankey chart zoom controls and stable node ids" do
    parent_category = @family.categories.create!(name: "Shopping", color: "#FF5733")
    subcategory = @family.categories.create!(name: "Groceries", parent: parent_category, color: "#33FF57")

    create_transaction(account: @family.accounts.first, name: "General shopping", amount: 100, category: parent_category)
    create_transaction(account: @family.accounts.first, name: "Grocery store", amount: 50, category: subcategory)

    get root_path

    assert_response :ok
    assert_select "[data-sankey-chart-target='zoomOutButton'][hidden]", count: 2

    chart = css_select("[data-controller='sankey-chart']").first
    sankey_data = JSON.parse(chart["data-sankey-chart-data-value"])

    assert_includes sankey_data.fetch("nodes").map { |node| node.fetch("id") }, "cash_flow_node"
    assert sankey_data.fetch("nodes").any? { |node| node.fetch("id").start_with?("expense_") }
  end

  test "changelog" do
    VCR.use_cassette("git_repository_provider/fetch_latest_release_notes") do
      get changelog_path
      assert_response :ok
    end
  end

  test "changelog with nil release notes" do
    # Mock the GitHub provider to return nil (simulating API failure or no releases)
    github_provider = mock
    github_provider.expects(:fetch_latest_release_notes).returns(nil)
    Provider::Registry.stubs(:get_provider).with(:github).returns(github_provider)

    get changelog_path
    assert_response :ok
    assert_select "h2", text: "Release notes unavailable"
    assert_select "a[href='https://github.com/we-promise/sure/releases']"
  end

  test "changelog with incomplete release notes" do
    # Mock the GitHub provider to return incomplete data (missing some fields)
    github_provider = mock
    incomplete_data = {
      avatar: nil,
      username: "maybe-finance",
      name: "Test Release",
      published_at: nil,
      body: nil
    }
    github_provider.expects(:fetch_latest_release_notes).returns(incomplete_data)
    Provider::Registry.stubs(:get_provider).with(:github).returns(github_provider)

    get changelog_path
    assert_response :ok
    assert_select "h2", text: "Test Release"
    # Should not crash even with nil values
  end
end
