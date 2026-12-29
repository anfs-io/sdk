# frozen_string_literal: true

# An extension file: it reopens the Item the store's item type built (never declares it), to add
# what only this app wants. A rule that must hold is the schema's or the tool's, never only here;
# code that grows in this file is a sign the schema should say it.
class Item
  # the items that wait on the person, ready to be taken
  scope :ready_for_me, -> { where(state: "ready", needs: "person") }

  # not done yet: item.blocked_by.open (seaside: a filter, never a field of its own)
  scope :open, -> { where(state: %w[draft ready]) }

  # a class method, not a scope: a relation asks its model for it, under its own scope
  def self.next_up(count = 5) = where(state: "ready").order(:priority, :id).limit(count)

  # a form's own rule: a title is a phrase, not a sentence
  validates :title, format: { without: /\.\z/, message: "ends without a full stop" }

  def waiting? = blocked_by.open.any?
end
