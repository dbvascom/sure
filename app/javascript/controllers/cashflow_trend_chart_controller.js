import { Controller } from "@hotwired/stimulus";
import * as d3 from "d3";
import { CHART_TOOLTIP_CLASSES } from "utils/chart_tooltip";

const parseDate = d3.timeParse("%Y-%m-%d");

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

    const points = (this.dataValue.points || []).map((point) => ({
      ...point,
      parsedDate: parseDate(point.date),
    }));
    if (points.length === 0 || this.element.clientWidth < 100) return;

    const width = this.element.clientWidth;
    const height = this.element.clientHeight;
    const margin = { top: 30, right: 24, bottom: 42, left: 64 };
    const innerWidth = width - margin.left - margin.right;
    const innerHeight = height - margin.top - margin.bottom;

    const svg = d3
      .select(this.element)
      .append("svg")
      .attr("width", width)
      .attr("height", height)
      .attr("role", "img")
      .attr("aria-label", "Income and spending over time");
    const group = svg
      .append("g")
      .attr("transform", `translate(${margin.left},${margin.top})`);

    const x = d3
      .scaleTime()
      .domain([parseDate(this.dataValue.start_date), parseDate(this.dataValue.end_date)])
      .range([0, innerWidth]);
    const maxValue = d3.max(points, (point) => Math.max(point.income, point.expense)) || 0;
    const y = d3.scaleLinear().domain([0, maxValue || 1]).nice().range([innerHeight, 0]);
    const currency = new Intl.NumberFormat(undefined, {
      style: "currency",
      currency: this.dataValue.currency,
      maximumFractionDigits: 0,
    });

    group
      .append("g")
      .call(d3.axisLeft(y).ticks(5).tickFormat((value) => currency.format(value)))
      .call((axis) => axis.select(".domain").remove())
      .call((axis) => axis.selectAll("text").attr("class", "text-secondary"))
      .call((axis) =>
        axis
          .selectAll("line")
          .attr("x2", innerWidth)
          .attr("stroke", "var(--color-border-primary)"),
      );

    const tickCount = Math.max(2, Math.min(points.length, Math.floor(innerWidth / 100)));
    group
      .append("g")
      .attr("transform", `translate(0,${innerHeight})`)
      .call(d3.axisBottom(x).ticks(tickCount).tickFormat(this.tickFormatter))
      .call((axis) => axis.select(".domain").remove())
      .call((axis) => axis.selectAll("line").remove())
      .call((axis) => axis.selectAll("text").attr("class", "text-secondary"));

    this.drawGap(group, points, x, y);
    this.drawLine(group, points, x, y, "income", "var(--color-success)");
    this.drawLine(group, points, x, y, "expense", "var(--color-destructive)");
    this.drawEvents(group, x, innerHeight);
    this.drawTooltip(group, points, x, innerWidth, innerHeight, currency);
  }

  drawGap(group, points, x, y) {
    points.slice(0, -1).forEach((point, index) => {
      const next = points[index + 1];
      const surplus = point.income + next.income >= point.expense + next.expense;
      group
        .append("path")
        .attr(
          "d",
          `M${x(point.parsedDate)},${y(point.income)} L${x(next.parsedDate)},${y(next.income)} L${x(next.parsedDate)},${y(next.expense)} L${x(point.parsedDate)},${y(point.expense)} Z`,
        )
        .attr("fill", surplus ? "var(--color-success)" : "var(--color-destructive)")
        .attr("fill-opacity", 0.12);
    });
  }

  drawLine(group, points, x, y, key, color) {
    group
      .append("path")
      .datum(points)
      .attr("fill", "none")
      .attr("stroke", color)
      .attr("stroke-width", 2)
      .attr("stroke-linejoin", "round")
      .attr("stroke-linecap", "round")
      .attr("d", d3.line().x((point) => x(point.parsedDate)).y((point) => y(point[key])));
  }

  drawEvents(group, x, innerHeight) {
    (this.dataValue.events || []).forEach((event, index) => {
      const eventX = x(parseDate(event.date));
      group
        .append("line")
        .attr("x1", eventX)
        .attr("x2", eventX)
        .attr("y1", 0)
        .attr("y2", innerHeight)
        .attr("stroke", "var(--color-text-secondary)")
        .attr("stroke-dasharray", "4 4");
      group
        .append("circle")
        .attr("cx", eventX)
        .attr("cy", innerHeight)
        .attr("r", 4)
        .attr("fill", "var(--color-text-primary)");
      group
        .append("text")
        .attr("x", eventX + 4)
        .attr("y", innerHeight - 8 - (index % 2) * 14)
        .attr("class", "text-secondary")
        .style("font-size", "11px")
        .text(event.title);
    });
  }

  drawTooltip(group, points, x, width, height, currency) {
    const tooltip = d3.select(this.element).append("div").attr("class", `${CHART_TOOLTIP_CLASSES} opacity-0 top-0`);
    const guideline = group.append("line").attr("stroke", "var(--color-text-secondary)").attr("stroke-dasharray", "3 3").attr("opacity", 0);
    const bisect = d3.bisector((point) => point.parsedDate).center;

    group
      .append("rect")
      .attr("width", width)
      .attr("height", height)
      .attr("fill", "transparent")
      .on("mousemove", (mouseEvent) => {
        const [mouseX] = d3.pointer(mouseEvent);
        const point = points[bisect(points, x.invert(mouseX))];
        if (!point) return;
        guideline.attr("x1", x(point.parsedDate)).attr("x2", x(point.parsedDate)).attr("y1", 0).attr("y2", height).attr("opacity", 1);

        tooltip.selectAll("*").remove();
        tooltip.append("p").attr("class", "text-xs text-secondary mb-1").text(point.label);
        tooltip.append("p").attr("class", "text-sm font-medium text-primary").text(`Income: ${currency.format(point.income)}`);
        tooltip.append("p").attr("class", "text-sm font-medium text-primary").text(`Spending: ${currency.format(point.expense)}`);
        if (point.projected_loan_payments > 0) {
          tooltip.append("p").attr("class", "text-xs text-secondary").text(`Includes projected loans: ${currency.format(point.projected_loan_payments)}`);
        }
        const gap = point.income - point.expense;
        tooltip.append("p").attr("class", gap >= 0 ? "text-sm text-success" : "text-sm text-destructive").text(`Gap: ${currency.format(gap)}`);
        const [tooltipX, tooltipY] = d3.pointer(mouseEvent, this.element);
        const tooltipWidth = tooltip.node()?.offsetWidth || 180;
        const left = Math.min(tooltipX + 12, this.element.clientWidth - tooltipWidth - 8);
        tooltip.style("opacity", 1).style("left", `${Math.max(8, left)}px`).style("top", `${Math.max(8, tooltipY - 70)}px`);
      })
      .on("mouseleave", () => {
        guideline.attr("opacity", 0);
        tooltip.style("opacity", 0);
      });
  }

  tickFormatter = (date) => {
    if (this.dataValue.interval === "year") return d3.timeFormat("%Y")(date);
    if (this.dataValue.interval === "quarter") return `Q${Math.floor(date.getMonth() / 3) + 1} ${date.getFullYear()}`;
    return d3.timeFormat("%b %Y")(date);
  };
}
