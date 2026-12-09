module LoadManagement
  # Regras determinísticas de sinalização de carga do microciclo.
  #
  # Combina regras do protocolo com decisões do modelo (dor e faixa de redução):
  # - REDUÇÃO quando a PSE indica "muito difícil" (CR-10 >= 7) em duas ou mais sessões
  #   consecutivas, quando a adesão ao plano fica abaixo de 60% ou quando o atleta relata dor;
  # - PROGRESSÃO quando 100% das sessões foram cumpridas com PSE fácil/moderada (CR-10 <= 3)
  #   e o pace médio melhorou em relação à semana anterior;
  # - MANUTENÇÃO (0%) nos demais casos.
  #
  # Classe pura (sem Rails) para poder ser testada e simulada isoladamente.
  class TrainingLoadRules
    REDUCE = "reduce".freeze
    MAINTAIN = "maintain".freeze
    PROGRESS = "progress".freeze

    EASY_MAX_RPE = 3
    VERY_HARD_MIN_RPE = 7
    CONSECUTIVE_VERY_HARD = 2
    MIN_ADHERENCE_PCT = 60.0

    # Percentuais permitidos por sinalizador (faixas do modelo).
    RANGES = {
      REDUCE => (10..15),
      MAINTAIN => (0..0),
      PROGRESS => (5..10)
    }.freeze

    Session = Struct.new(:completed, :rpe, :duration_min, :pain, keyword_init: true)
    Result = Struct.new(:flag, :range, :reasons, :indicators, keyword_init: true)

    # sessions: sessões prescritas do microciclo analisado, em ordem cronológica.
    # pace_prev / pace_curr: pace médio (s/km) das corridas da semana anterior e da semana
    # analisada; nil quando não há dado.
    def self.evaluate(sessions:, pace_prev: nil, pace_curr: nil)
      new(sessions, pace_prev, pace_curr).evaluate
    end

    def initialize(sessions, pace_prev, pace_curr)
      @sessions = Array(sessions)
      @pace_prev = pace_prev
      @pace_curr = pace_curr
    end

    def evaluate
      indicators = compute_indicators
      flag, reasons = decide(indicators)
      Result.new(flag: flag, range: RANGES.fetch(flag), reasons: reasons, indicators:
indicators)
    end

    private

    def compute_indicators
      completed = @sessions.select(&:completed)
      rpes = completed.map(&:rpe).compact
      loads = completed.select { |s| s.rpe && s.duration_min }.map { |s| s.rpe *
s.duration_min }
      planned = @sessions.size

      {
        planned_sessions: planned,
        completed_sessions: completed.size,
        adherence_pct: planned.zero? ? nil : (completed.size * 100.0 / planned).round(1),
        rpe_values: rpes,
        rpe_mean: rpes.empty? ? nil : (rpes.sum.to_f / rpes.size).round(2),
        rpe_missing: completed.count { |s| s.rpe.nil? },
        session_loads: loads,
        weekly_load: loads.sum,
        max_consecutive_very_hard: max_consecutive_very_hard(completed),
        all_easy: !completed.empty? && completed.all? { |s| s.rpe && s.rpe <= EASY_MAX_RPE
},
        pain_reported: completed.any? { |s| s.pain == true },
        pace_prev_s_per_km: @pace_prev,
        pace_curr_s_per_km: @pace_curr,
        pace_improved: (@pace_prev && @pace_curr) ? @pace_curr < @pace_prev : nil
      }
    end

    def max_consecutive_very_hard(completed)
      best = 0
      run = 0
      completed.each do |session|
        next if session.rpe.nil?

        if session.rpe >= VERY_HARD_MIN_RPE
          run += 1
          best = run if run > best
        else
          run = 0
        end
      end
      best
    end

    def decide(ind)
      return [ MAINTAIN, [ "no_sessions_planned" ] ] if ind[:planned_sessions].zero?

      reasons = []
      reasons << "pain_reported" if ind[:pain_reported]
      reasons << "consecutive_very_hard_rpe" if ind[:max_consecutive_very_hard] >=
CONSECUTIVE_VERY_HARD
      reasons << "adherence_below_60" if ind[:adherence_pct] < MIN_ADHERENCE_PCT
      return [ REDUCE, reasons ] unless reasons.empty?

      progression_blockers = []
      progression_blockers << "adherence_below_100" if ind[:adherence_pct] < 100.0
      progression_blockers << "rpe_not_all_easy" unless ind[:all_easy]
      progression_blockers << "pace_unknown" if ind[:pace_improved].nil?
      progression_blockers << "pace_not_improved" if ind[:pace_improved] == false

      if progression_blockers.empty?
        [ PROGRESS, [ "full_adherence_easy_rpe_pace_improved" ] ]
      else
        [ MAINTAIN, progression_blockers ]
      end
    end
  end
end
