# frozen_string_literal: true

require "test_helper"

# Anfs::GraphLayout (elk Q6: Backlog.md's layoutFlow ported): the cards' places on its grid (a
# column 234 px, a row 98, the header 36) and the edges' paths
class GraphLayoutTest < UiTest
  Node = Anfs::GraphLayout::Node
  Position = Anfs::GraphLayout::Position

  def layout(*nodes, recommended: nil) = Anfs::GraphLayout.new(nodes, recommended:)

  def at(graph, id) = graph.positions.fetch(id).then { [it.x, it.y] }

  test "a chain: a column per step, one row, each edge a curve from a card's right to the next's left" do
    graph = layout(Node.new(id: "a", step: 0), Node.new(id: "b", step: 1, blockers: ["a"]),
                   Node.new(id: "c", step: 2, blockers: ["b"]))
    assert_equal([[0, 36], [234, 36], [468, 36]], %w[a b c].map { at(graph, it) })
    assert_equal({ 0 => ["a"], 1 => ["b"], 2 => ["c"] }, graph.columns)
    assert_equal [662, 134], [graph.width, graph.height]
    link = graph.links.find { it.from == "a" }
    assert_equal ["b", "M194,78 C218,78 210,78 231,78", 231, 78], [link.to, link.line, link.x, link.y]
    assert_equal 2, graph.links.size
  end

  test "a fork gives its children rows side by side, the parent centred on them" do
    graph = layout(Node.new(id: "a", step: 0), Node.new(id: "b", step: 1, blockers: ["a"]),
                   Node.new(id: "c", step: 1, blockers: ["a"]))
    assert_equal [0, 85], at(graph, "a")
    assert_equal [[234, 36], [234, 134]], %w[b c].map { at(graph, it) }.sort_by(&:last)
    assert_equal 232, graph.height
  end

  test "two chains in bands of their own, the recommended item's first" do
    nodes = [Node.new(id: "a", step: 0), Node.new(id: "b", step: 1, blockers: ["a"]),
             Node.new(id: "x", step: 0), Node.new(id: "y", step: 1, blockers: ["x"])]
    graph = layout(*nodes)
    assert_equal [[0, 36], [0, 134]], [at(graph, "a"), at(graph, "x")]
    graph = layout(*nodes, recommended: "y")
    assert_equal [[0, 134], [0, 36]], [at(graph, "a"), at(graph, "x")]
  end

  test "an edge that skips a column: straight in a free row, routed under the chain past a card" do
    graph = layout(Node.new(id: "a", step: 0), Node.new(id: "b", step: 1, blockers: ["a"]),
                   Node.new(id: "c", step: 2, blockers: %w[b a]))
    routed = graph.links.find { it.from == "a" && it.to == "c" }
    assert_equal "M194,78 h16 V127 H428 h16 V78 H465", routed.line
    graph = layout(Node.new(id: "a", step: 0), Node.new(id: "b", step: 1, blockers: ["a"]),
                   Node.new(id: "z", step: 0), Node.new(id: "w", step: 2, blockers: ["z"]))
    straight = graph.links.find { it.from == "z" }
    assert_equal "M194,176 H428 C452,176 444,176 465,176", straight.line
  end

  test "independent items (step 0, no edge) and the unresolved (no step; a step whose blocker is not here) apart" do
    graph = layout(Node.new(id: "a", step: 0), Node.new(id: "b", step: 1, blockers: ["a"]),
                   Node.new(id: "i", step: 0), Node.new(id: "s", step: nil), Node.new(id: "t", step: 2))
    assert_equal ["i"], graph.independent
    assert_equal %w[t s], graph.stalled
    refute graph.positions.key?("i")
    assert_equal 0, layout(Node.new(id: "i", step: 0)).width
  end

  test "a path is the item, its ancestors and its descendants, never a sibling" do
    graph = layout(Node.new(id: "a", step: 0), Node.new(id: "b", step: 1, blockers: ["a"]),
                   Node.new(id: "c", step: 1, blockers: ["a"]), Node.new(id: "d", step: 2, blockers: ["b"]))
    assert_equal Set["b", "a", "d"], graph.path("b")
    assert_equal Set["a", "b", "c", "d"], graph.path("a")
    assert_equal Set["a"], graph.ancestors("c")
    assert_equal Set["b", "d"], graph.descendants("a") - Set["c"]
  end
end
