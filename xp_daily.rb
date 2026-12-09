# Calendário sintético. A importação atualiza a sequência antes de premiar a corrida.
daily_results = []
$artifact[:weekly_fixtures].each do |fixture|
  n = fixture[:sessions]
  scenario = fixture[:scenario]
  weekdays = n == 3 ? [0, 2, 4] : [0, 1, 3, 5]
  %w[seguir ignorar extra].each do |behavior|
    member = SquadMember.new
    dates = []
    weekly = []
    (1..4).each do |week|
      week_start = Date.new(2026, 11, 2) + (week - 1) * 7
      prescribed = fixture[:weeks][week]
      baseline = distribute(baseline_volume(fixture[:base_km], week), n)
      events = []
      scenario_sessions(scenario, week, n).each_with_index do |session, i|
        next unless session.completed
        distance = behavior == 'ignorar' ? [prescribed[i], baseline[i]].max : prescribed[i]
        events << [weekdays[i], distance]
      end
      events << [6, prescribed.sum / n.to_f] if behavior == 'extra'
      points = 0
      unless scenario == 'sem_strava'
        events.each do |offset, distance|
          today = week_start + offset
          dates << today
          Date.test_today = today
          user = Struct.new(:activities).new(ActivitiesDouble.new(dates))
          member.streak = XpService.send(:calculate_streak, user)
          pace = scenario == 'adaptado' ? 400 - 4 * (week - 1) : 400
          activity = ActivityDouble.new(distance, distance * pace, distance * 1000, false, false)
          points += XpService.calculate_xp(activity, member)
        end
      end
      weekly << points
    end
    daily_results << {profile: fixture[:profile], scenario: scenario, behavior: behavior,
                      weekly_xp: weekly, total_xp: weekly.sum}
  end
end
$artifact[:xp_daily] = daily_results
