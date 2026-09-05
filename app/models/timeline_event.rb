class TimelineEvent < ApplicationRecord
  belongs_to :family

  validates :title, :occurred_on, presence: true

  scope :chronological, -> { order(:occurred_on, :created_at) }
  scope :within, ->(range) { where(occurred_on: range) }
end
