import { Controller } from "@hotwired/stimulus";
import * as d3 from "d3";
import { CHART_TOOLTIP_CLASSES } from "utils/chart_tooltip";

export default class extends Controller {
  static values = { data: Object };

  connect() {
    this.resizeObserver = new ResizeObserver(() => this.draw());
    this.resizeObserver.observe(this.element);
    this.draw();
  }

  disconnect() {
    this.resizeObserver?.disconnect();
  }

  draw() {
    d3.select(this.element).selectAll("*").remove();
    const points = this.dataValue.points || [];
    if (points.length === 0 || this.element.clientWidth < 100) return;

    const width = this.element.clientWidth;
    const height = this.element.clientHeight;
    const margin = { top: 24, right: 24, bottom: 42, left: 64 };
    const innerWidth = width - margin.left - margin.right;
    const innerHeight = height - margin.top - margin.bottom;
    const svg = d3.select(this.element).append("svg").attr("width", width).attr("height", height).attr("role", "img").attr("aria-label", "Yearly income and spending comparison");
    const group = svg.append("g").attr("transform", `translate(${margin.left},${margin.top})`);
    const years = points.map((point) => String(point.year));
    const x = d3.scaleBand().domain(years).range([0, innerWidth]).padding(0.2);
    const projectionMode = this.dataValue.show_projections;
    const maximum = d3.max(points, (point) => projectionMode ? Math.max(0, point.profit_loss) : Math.max(point.income, point.expense, point.profit_loss)) || 0;
    const minimum = d3.min(points, (point) => Math.min(0, point.profit_loss)) || 0;
    const y = d3.scaleLinear().domain([minimum, maximum || 1]).nice().range([innerHeight, 0]);
    const currency = new Intl.NumberFormat(undefined, { style: "currency", currency: this.dataValue.currency, maximumFractionDigits: 0 });

    group.append("g").call(d3.axisLeft(y).ticks(5).tickFormat((value) => currency.format(value)))
      .call((axis) => axis.select(".domain").remove())
      .call((axis) => axis.selectAll("text").attr("class", "text-secondary"))
      .call((axis) => axis.selectAll("line").attr("x2", innerWidth).attr("stroke", "var(--color-border-primary)"));
    group.append("g").attr("transform", `translate(0,${innerHeight})`).call(d3.axisBottom(x).tickSize(0))
      .call((axis) => axis.select(".domain").remove())
      .call((axis) => axis.selectAll("text").attr("class", "text-secondary"));
    group.append("line").attr("x1", 0).attr("x2", innerWidth).attr("y1", y(0)).attr("y2", y(0)).attr("stroke", "var(--color-text-secondary)").attr("stroke-opacity", 0.55);

    const tooltip = d3.select(this.element).append("div").attr("class", `${CHART_TOOLTIP_CLASSES} opacity-0 top-0`);
    const colorFor = (point) => point.profit_loss >= 0 ? "var(--color-success)" : "var(--color-destructive)";
    const showTooltip = (mouseEvent, point, key = "profit_loss") => {
      tooltip.selectAll("*").remove();
      tooltip.append("p").attr("class", "text-xs text-secondary mb-1").text(`${point.year}${point.projected ? " · Projected" : ""}`);
      const label = key === "income" ? "Income" : key === "expense" ? "Spending" : point.profit_loss >= 0 ? "Profit" : "Loss";
      const value = key === "profit_loss" ? Math.abs(point.profit_loss) : point[key];
      tooltip.append("p").attr("class", "text-sm font-medium text-primary").text(`${label}: ${currency.format(value)}`);
      if (projectionMode && !point.projected) tooltip.append("p").attr("class", "text-xs text-secondary mt-1").text(`Income: ${currency.format(point.income)} · Spending: ${currency.format(point.expense)}`);
      if (point.projected_loan_payments > 0 && (projectionMode || key === "expense")) tooltip.append("p").attr("class", "text-xs text-secondary mt-1").text(`Includes projected loans: ${currency.format(point.projected_loan_payments)}`);
      const [pointerX, pointerY] = d3.pointer(mouseEvent, this.element);
      const tooltipWidth = tooltip.node()?.offsetWidth || 190;
      const left = Math.min(pointerX + 12, this.element.clientWidth - tooltipWidth - 8);
      tooltip.style("opacity", 1).style("left", `${Math.max(8, left)}px`).style("top", `${Math.max(8, pointerY - 55)}px`);
    };

    if (projectionMode) {
      group.selectAll("rect.profit-loss-bar").data(points).join("rect").attr("class", "profit-loss-bar")
        .attr("x", (point) => x(String(point.year))).attr("y", (point) => Math.min(y(0), y(point.profit_loss)))
        .attr("width", x.bandwidth()).attr("height", (point) => Math.abs(y(point.profit_loss) - y(0)))
        .attr("rx", 2).attr("fill", colorFor)
        .attr("fill-opacity", (point) => point.projected ? 0.3 : 1)
        .attr("stroke", (point) => point.projected ? colorFor(point) : "none")
        .attr("stroke-width", (point) => point.projected ? 2 : 0)
        .attr("stroke-dasharray", (point) => point.projected ? "5 4" : null)
        .on("mousemove", (mouseEvent, point) => showTooltip(mouseEvent, point))
        .on("mouseleave", () => tooltip.style("opacity", 0));

      group.selectAll("line.trend-segment").data(points.slice(0, -1).map((point, index) => [point, points[index + 1]])).join("line")
        .attr("class", "trend-segment")
        .attr("x1", ([point]) => x(String(point.year)) + x.bandwidth() / 2)
        .attr("y1", ([point]) => y(point.profit_loss))
        .attr("x2", (([, point]) => x(String(point.year)) + x.bandwidth() / 2))
        .attr("y2", (([, point]) => y(point.profit_loss)))
        .attr("stroke", "#2563eb").attr("stroke-width", 3).attr("stroke-linecap", "round").attr("pointer-events", "none");
      group.selectAll("circle.trend-point").data(points).join("circle").attr("class", "trend-point")
        .attr("cx", (point) => x(String(point.year)) + x.bandwidth() / 2).attr("cy", (point) => y(point.profit_loss))
        .attr("r", 4).attr("fill", "#2563eb").attr("stroke", "var(--color-surface)").attr("stroke-width", 2).attr("pointer-events", "none");
    } else {
      const series = d3.scaleBand().domain(["income", "expense", "profit_loss"]).range([0, x.bandwidth()]).padding(0.08);
      group.selectAll("g.year-bars").data(points).join("g").attr("class", "year-bars").attr("transform", (point) => `translate(${x(String(point.year))},0)`)
        .selectAll("rect").data((point) => ["income", "expense", "profit_loss"].map((key) => ({ key, point }))).join("rect")
        .attr("x", ({ key }) => series(key)).attr("y", ({ key, point }) => Math.min(y(0), y(point[key])))
        .attr("width", series.bandwidth()).attr("height", ({ key, point }) => Math.abs(y(point[key]) - y(0)))
        .attr("rx", 2).attr("fill", ({ key, point }) => key === "income" ? "#3b82f6" : key === "expense" ? "#facc15" : colorFor(point))
        .on("mousemove", (mouseEvent, { key, point }) => showTooltip(mouseEvent, point, key))
        .on("mouseleave", () => tooltip.style("opacity", 0));
    }
  }
}
