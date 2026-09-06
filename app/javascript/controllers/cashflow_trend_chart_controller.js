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
    const margin = { top: 30, right: 24, bottom: 60, left: 64 };
    const innerWidth = width - margin.left - margin.right;
    const eventMarkers = this.layoutEventMarkers(this.dataValue.events || [], innerWidth);
    const eventLaneCount = d3.max(eventMarkers, (marker) => marker.lane + 1) || 0;
    margin.bottom += Math.max(0, eventLaneCount - 1) * 14;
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
    this.drawTooltip(group, points, x, innerWidth, innerHeight, currency);
    this.drawEvents(group, eventMarkers, innerHeight);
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

  layoutEventMarkers(events, innerWidth) {
    const eventScale = d3
      .scaleTime()
      .domain([parseDate(this.dataValue.start_date), parseDate(this.dataValue.end_date)])
      .range([0, innerWidth]);
    const lastXByLane = [];

    return events
      .map((event) => ({ event, x: eventScale(parseDate(event.date)) }))
      .sort((left, right) => left.x - right.x)
      .map((marker) => {
        let lane = lastXByLane.findIndex((lastX) => marker.x - lastX >= 18);
        if (lane === -1) lane = lastXByLane.length;
        lastXByLane[lane] = marker.x;
        return { ...marker, lane };
      });
  }

  drawEvents(group, markers, innerHeight) {
    const tooltip = d3
      .select(this.element)
      .append("div")
      .attr("class", `${CHART_TOOLTIP_CLASSES} opacity-0 top-0 max-w-72`)
      .style("pointer-events", "none")
      .attr("role", "tooltip")
      .attr("aria-hidden", "true");

    markers.forEach(({ event, x: eventX, lane }) => {
      const eventY = innerHeight + 30 + lane * 14;
      group
        .append("line")
        .attr("x1", eventX)
        .attr("x2", eventX)
        .attr("y1", innerHeight + 4)
        .attr("y2", eventY - 5)
        .attr("stroke", "var(--color-border-secondary)")
        .attr("stroke-dasharray", "2 2")
        .attr("pointer-events", "none");

      const dot = group
        .append("circle")
        .attr("cx", eventX)
        .attr("cy", eventY)
        .attr("r", 4)
        .attr("fill", "var(--color-text-primary)")
        .attr("stroke", "transparent")
        .attr("stroke-width", 8)
        .style("cursor", "help")
        .attr("tabindex", 0)
        .attr("role", "img")
        .attr("aria-label", `${event.title}, ${this.formattedEventDate(event.date)}`)
        .on("mouseenter", () => this.showEventTooltip(tooltip, event, dot.node()))
        .on("focus", () => this.showEventTooltip(tooltip, event, dot.node()))
        .on("mouseleave", () => this.hideEventTooltip(tooltip))
        .on("blur", () => this.hideEventTooltip(tooltip));
    });
  }

  formattedEventDate(date) {
    return new Intl.DateTimeFormat(undefined, { dateStyle: "long" }).format(parseDate(date));
  }

  showEventTooltip(tooltip, event, dotNode) {
    tooltip.selectAll("*").remove();
    tooltip.append("p").attr("class", "text-sm font-medium text-primary").text(event.title);
    tooltip.append("p").attr("class", "text-xs text-secondary mt-1").text(this.formattedEventDate(event.date));
    if (event.description) {
      tooltip.append("p").attr("class", "text-xs text-secondary mt-2 whitespace-normal").text(event.description);
    }

    tooltip.attr("aria-hidden", "false").style("opacity", 1);
    const chartRect = this.element.getBoundingClientRect();
    const dotRect = dotNode.getBoundingClientRect();
    const tooltipWidth = tooltip.node()?.offsetWidth || 240;
    const tooltipHeight = tooltip.node()?.offsetHeight || 100;
    const dotX = dotRect.left - chartRect.left + dotRect.width / 2;
    const dotY = dotRect.top - chartRect.top;
    const left = Math.min(dotX + 10, this.element.clientWidth - tooltipWidth - 8);
    const top = Math.max(8, dotY - tooltipHeight - 10);
    tooltip.style("left", `${Math.max(8, left)}px`).style("top", `${top}px`);
  }

  hideEventTooltip(tooltip) {
    tooltip.attr("aria-hidden", "true").style("opacity", 0);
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
