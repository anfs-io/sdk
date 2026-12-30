# frozen_string_literal: true

require "test_helper"
require "anfs/scales"

# The charts' arithmetic (Anfs::Scales, scales.ts ported: elk Q6), its values as scales.ts gives them
class ScalesTest < UiTest
  S = Anfs::Scales

  test "nice ticks: steps of 1, 2 or 5 times a power of ten, covering both ends" do
    assert_equal [0, 20, 40], S.ticks(0, 37)
    assert_equal [0, 500, 1000, 1500], S.ticks(0, 1234)
    assert_equal [0, 2, 4, 6], S.ticks(0, 6)
    assert_equal [-10, 0, 10, 20], S.ticks(-5, 12)
    assert_equal [0, 0.1, 0.2, 0.3], S.ticks(0, 0.3)
    assert_equal [0, 100], S.ticks(0, 100, 2)
  end

  test "nothing to span: 0, half and a top above it; not a number: 0 and 1" do
    assert_equal [0, 2, 4], S.ticks(0, 0)
    assert_equal [0, 5, 10], S.ticks(8, 8)
    assert_equal [0, 1], S.ticks(0, Float::NAN)
  end

  test "a number as a chart says it" do
    values = [0, 7.0, 3.5, 1234, 12_400, 1_250_000, Float::INFINITY]
    assert_equal(%w[0 7 3.5 1.2k 12k 1.2M 0], values.map { S.number(it) })
    assert_equal "-1.5k", S.number(-1500)
  end

  test "a linear scale, and an empty domain onto the range's middle" do
    y = S.linear([0, 40], [120, 0])
    assert_in_delta 90.0, y.call(10)
    assert_in_delta 0.0, y.call(40)
    assert_in_delta 60.0, S.linear([3, 3], [120, 0]).call(3)
  end

  test "the smooth line and its area: cubic segments with their controls at the mid x" do
    assert_equal "", S.line([])
    assert_equal "M 4 5", S.line([[4, 5]])
    assert_equal "M 0.00 10.00 C 10.00 10.00, 10.00 4.00, 20.00 4.00", S.line([[0, 10], [20, 4]])
    assert_equal "M 0.00 10.00 C 10.00 10.00, 10.00 4.00, 20.00 4.00 L 20.00 30.00 L 0.00 30.00 Z",
                 S.area([[0, 10], [20, 4]], 30)
  end
end
