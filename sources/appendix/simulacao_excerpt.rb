module AppendixSimulation
  Rules=LoadManagement::TrainingLoadRules
  Guardrail=LoadManagement::AdjustmentGuardrail
def self.oraculo_v2(flag)
      case flag
      when Rules::PROGRESS then { "adjustment_type" => "increase", "adjustment_percentage" => 10 }
      when Rules::REDUCE then { "adjustment_type" => "decrease", "adjustment_percentage" =>
10 }
      else { "adjustment_type" => "maintain", "adjustment_percentage" => 0 }
      end
    end

    def self.injecao_de_falhas(quantidade: 10_000, semente: 2026)
      aleatorio = Random.new(semente)
      tipos = [ "increase", "decrease", "maintain", "aumentar", "", nil ]

      Rules::RANGES.keys.map do |flag|
        contagem = Hash.new(0)

        quantidade.times do
          pct = case aleatorio.rand(10)
          when 0 then nil
          when 1 then "muito"
          else (aleatorio.rand * 150 - 50).round(1)
          end
          saida = { "adjustment_type" => tipos[aleatorio.rand(tipos.size)],
"adjustment_percentage" => pct }

          contagem[:v1_fora_do_protocolo] += 1 unless dentro_do_protocolo?(flag,
variacao_v1(saida))

          decisao = Guardrail.apply(flag: flag, llm_output: saida)
          sinal = decisao.adjustment_type == "decrease" ? -1 : 1
          contagem[:v2_fora_do_protocolo] += 1 unless dentro_do_protocolo?(flag, sinal *
decisao.percentage)
          contagem["v2_#{decisao.reason}".to_sym] += 1
        end

        { sinalizador: flag, saidas: quantidade, v1_fora_do_protocolo: 0,
v2_fora_do_protocolo: 0 }.merge(contagem)
      end
    end

end
