module AlertsHelper
  def alert_observation_time(event_time)
    format = "%Y-%m-%d %H:%M:%S"
    format += ".%6N" unless event_time.usec.zero?
    time_tag event_time, format:, datetime: event_time.iso8601(6)
  end
end
