# frozen_string_literal: true

require "test_helper"

# Views::Jump (elk Q12): Search or jump to's dialog, its field, the commands' group and the search's
# frame; with no search plugin, the commands alone
class JumpTest < UiTest
  Search = Data.define(:path, :label)

  test "a dialog with its field, the commands' group (hidden until a row is chosen) and the results' frame" do
    page = Views::Jump.new(search: Search.new("/anfs/technical/docs/search", "Search")).call
    assert_includes page, '<dialog class="jump" aria-label="Search or jump to" data-controller="jump" ' \
                          'data-jump-path-value="/anfs/technical/docs/search"'
    assert_includes page, '<form action="/anfs/technical/docs/search" method="get" role="search" class="jump-form"'
    assert_includes page, '<input type="search" name="q" placeholder="Search or jump to…"'
    assert_includes page, '<div class="jump-group" hidden data-jump-target="commands">' \
                          '<p class="caption">Commands</p><ul></ul>'
    assert_includes page, '<turbo-frame id="jump" target="_top" data-jump-target="frame"></turbo-frame>'
  end

  test "no search plugin: the commands alone" do
    page = Views::Jump.new.call
    assert_includes page, 'placeholder="Jump to…"'
    refute_includes page, "turbo-frame"
    refute_includes page, "<form"
  end
end
