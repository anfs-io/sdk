# frozen_string_literal: true

require "test_helper"

# Anfs::PageUpdates' first message (anfs-k8nhl): the process serving, so a page another drew
# reloads itself; then what it sent before
class PageUpdatesServedTest < UiTest
  # The socket: what was written, then a closed connection
  class Socket
    attr_reader :writes

    def initialize(limit)
      @limit = limit
      @writes = []
    end

    def write(text)
      raise Errno::EPIPE if @writes.size == @limit

      @writes << text
    end

    def close = nil
  end

  def stream(target:, served:, limit: 2)
    socket = Socket.new(limit)
    content = -> { Views::Markdown.new("x") }
    PageUpdates.new(hub: Anfs::Hub.new, target:, keys: nil, keepalive: 0.01, served:, &content).call(socket)
    socket.writes
  end

  test "says first which process serves, as the served element replaced, then the page's part" do
    writes = stream(target: "overview", served: "b00t")

    assert_equal %(data: <turbo-stream action="replace" target="anfs-served"><template><span id="anfs-served" ) +
                 %(hidden data-reload-target="served" data-served="b00t"></span></template></turbo-stream>\n\n),
                 writes[0]
    assert writes[1].start_with?('data: <turbo-stream action="replace" target="overview">')
  end

  test "says it on a plugin's page too, and nothing of it without served" do
    assert_includes stream(target: nil, served: "b00t")[0], 'data-served="b00t"'
    assert_equal ": connected\n\n", stream(target: nil, served: nil, limit: 1)[0]
  end
end
