module LoadManagement
  # Teto de progressão semanal: o volume prescrito de uma semana não pode passar de
  # 110% do volume prescrito na semana anterior (compromisso do TCLE:
  # "impedindo progressões de volume superiores a 10% por semana").
  #
  # Vale para o plano inicial (semana 1 comparada ao volume de referência do atleta)
  # e para cada ajuste semanal (semanas restantes comparadas à semana anterior).
  class WeeklyVolumeCap
    MAX_WEEKLY_INCREASE = 0.10

    # Volume de referência mínimo (km/semana) para quem ainda não corre ou corre
    # menos que isso. Corresponde ao limite do nível "iniciante" do protocolo
    # (menos de 5 km por semana).
    MIN_REFERENCE_KM = 5.0

    # volumes: Hash semana => km prescritos (semanas a partir da primeira a verificar)
    # reference_km: km prescritos na semana imediatamente anterior à primeira da lista
    # fixed: Hash semana => km que não podem ser alterados (treinos já concluídos)
    # Retorna Hash semana => fator de escala a aplicar à parte ajustável da semana
    # (1.0 quando a semana já respeita o teto).
    def self.factors(volumes:, reference_km:, fixed: {}, max_increase: MAX_WEEKLY_INCREASE)
      previous = reference_km.to_f
      volumes.keys.sort.each_with_object({}) do |week, factors|
        volume = volumes[week].to_f
        locked = fixed.fetch(week, 0).to_f
        adjustable = volume - locked
        limit = previous * (1 + max_increase)

        if volume > limit && adjustable.positive?
          factors[week] = [ (limit - locked) / adjustable, 0.0 ].max
          previous = locked + adjustable * factors[week]
        else
          factors[week] = 1.0
          previous = volume
        end
      end
    end

    # Volume semanal de referência para o plano inicial: o maior entre o volume
    # declarado no cadastro e a média semanal de corrida no Strava (últimas semanas),
    # nunca abaixo de MIN_REFERENCE_KM.
    def self.reference_km(declared_km:, strava_weekly_kms: [])
      strava = Array(strava_weekly_kms).map(&:to_f)
      strava_mean = strava.empty? ? 0.0 : strava.sum / strava.size
      [ declared_km.to_f, strava_mean, MIN_REFERENCE_KM ].max.round(2)
    end

    # Arredonda para baixo (2 casas) para que o arredondamento nunca estoure o teto.
    # A tolerância absorve o erro de ponto flutuante (1,65 x 5/5,5 = 1,4999999999999998),
    # que faria a "manutenção" perder 0,01 km por sessão a cada ajuste.
    def self.floor_km(value)
      ((value.to_f * 100) + 1e-6).floor / 100.0
    end
  end
end
    