# frozen_string_literal: true

require "test_helper"

# Views::ChartFrame and Views::Charts (elk Q11): Phlex SVG on Anfs::Scales, a mark's colour its
# swatch's class, a mark's <title> its tooltip, every chart's numbers in a table
class ChartsTest < UiTest
  C = Views::Charts
  Part = C::StackedBar::Part
  Week = C::Trend::Week

  test "the frame: its caption and note, a legend of swatches and words, Show data as a table" do
    page = Views::ChartFrame.new(caption: "Throughput", note: "+4 / -1", legend: [%w[series-2 Created], %w[line Open]],
                                 head: %w[Week Created], rows: [["W51", 2]]).call { "the chart" }
    assert_match(%r{<figure class="chart-frame"><div class="chart-head"><p class="caption">Throughput</p>}, page)
    assert_match(%r{<span class="chart-note tabular-nums">\+4 / -1</span>}, page)
    assert_match(%r{<li><span class="chart-swatch" data-swatch="series-2" aria-hidden="true"></span>Created</li>}, page)
    assert_match(%r{<div class="chart-body">the chart</div>}, page)
    assert_match(%r{<details class="chart-data"><summary>Show data</summary><table>}, page)
    assert_match(%r{<td>W51</td><td class="num">2</td>}, page)
    refute_match(/chart-data/, Views::ChartFrame.new(caption: "Plain").call)
  end

  test "a stacked bar: each part its share less the gaps, nothing for an empty part or whole" do
    page = C::StackedBar.new(parts: [Part.new("Ready", 3, "state-ready"), Part.new("None", 0, "state-done"),
                                     Part.new("Active", 1, "state-active")], label: "States").call
    assert_match(/aria-label="States: Ready 3, Active 1"/, page)
    assert_includes(page, '<rect x="0.0" y="0" width="747.0" height="10" class="chart-mark" ' \
                          'data-swatch="state-ready"><title>Ready: 3</title>')
    assert_match(/<rect x="751.0" y="0" width="249.0" height="10" class="chart-mark" data-swatch="state-active">/, page)
    refute_match(/None/, page)
    assert_equal "", C::StackedBar.new(parts: [Part.new("Ready", 0, "state-ready")], label: "S").call
  end

  test "a sparkline: its line and last point; under two values, none" do
    page = C::Sparkline.new(values: [2, 0, 2], label: "Created").call
    assert_match(
      /<svg class="chart-spark" width="96" height="24" viewBox="0 0 96 24" role="img" aria-label="Created: 2, 0, 2">/,
      page
    )
    assert_match(/<path d="M 3.00 3.00 C 25.50 3.00, 25.50 21.00, 48.00 21.00 C/, page)
    assert_match(/<circle cx="93.0" cy="3.0" r="2.5" class="chart-dot">/, page)
    assert_equal "", C::Sparkline.new(values: [4], label: "x").call
  end

  test "a histogram: a bar a bucket, its count over it, an empty bucket a hairline" do
    page = C::Histogram.new(buckets: [["<1d", 0], ["1-3d", 4], ["4-7d", 2]], label: "Lead time").call
    assert_match(/viewBox="0 0 240 114"/, page)
    assert_includes(page, '<rect x="10" y="95" width="60" height="1" rx="2" class="chart-mark" ' \
                          'data-swatch="none"><title>&lt;1d: 0</title>')
    assert_match(/<rect x="90" y="16.0" width="60" height="80.0" rx="2" class="chart-mark" data-swatch="series-1">/,
                 page)
    assert_match(%r{<text x="120" y="12.0" class="chart-value">4</text>}, page)
    assert_match(%r{<text x="200" y="110" class="chart-tick">4-7d</text>}, page)
  end

  test "the weeks' trend: created and done as bars on one axis, open scope a line on its own" do
    page = C::Trend.new(weeks: [Week.new("W51", 2, 0, 6), Week.new("W52", 0, 1, 4)], label: "Weeks").call
    assert_match(/aria-label="Weeks: W51 2 created, 0 done, 6 open; W52 0 created, 1 done, 4 open"/, page)
    assert_match(%r{data-swatch="series-2"><title>W51: 2 created</title>}, page)
    assert_match(%r{data-swatch="series-3"><title>W52: 1 done</title>}, page)
    refute_match(/W51: 0 done/, page)
    assert_match(/<path d="M [^"]+ Z" class="chart-area">/, page)
    assert_match(%r{<title>W52: 4 open</title>}, page)
    assert_equal 2, page.scan(/class="chart-tick">W5\d</).size
    assert_equal "", C::Trend.new(weeks: [], label: "x").call
  end
end
