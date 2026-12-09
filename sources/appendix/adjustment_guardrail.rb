module LoadManagement
  # Validação aplicada DEPOIS da resposta do modelo de linguagem.
  #
  # O sinalizador das regras determinísticas é soberano: o tipo de ajuste precisa
  # corresponder a ele e o percentual precisa estar dentro da faixa permitida.
  # Quando o modelo diverge, o sistema corrige a saída e registra a divergência,
  # o que permite medir a taxa de divergência regra x modelo.
  class AdjustmentGuardrail
    TYPE_FOR_FLAG = {
      TrainingLoadRules::REDUCE => "decrease",
      TrainingLoadRules::MAINTAIN => "maintain",
      TrainingLoadRules::PROGRESS => "increase"
    }.freeze

    # Valor adotado quando a saída do modelo não pode ser usada: o extremo mais
    # conservador da faixa (maior redução, menor progressão).
    FALLBACK_PERCENTAGE = {
      TrainingLoadRules::REDUCE => 15,
      TrainingLoadRules::MAINTAIN => 0,
      TrainingLoadRules::PROGRESS => 5
    }.freeze

    VALID_TYPES = TYPE_FOR_FLAG.values.freeze

    # Motivos registrados em plan_adjustments.divergence_reason
    COMPLIANT = "compliant".freeze
    PERCENTAGE_CLAMPED = "percentage_clamped".freeze
    TYPE_OVERRIDDEN = "type_overridden".freeze
    INVALID_OUTPUT = "invalid_output".freeze
    LLM_UNAVAILABLE = "llm_unavailable".freeze

    Decision = Struct.new(:adjustment_type, :percentage, :divergent, :reason,
                          :llm_type, :llm_percentage, keyword_init: true)

    # flag: sinalizador de TrainingLoadRules
    # llm_output: Hash com "adjustment_type" e "adjustment_percentage", ou nil quando
    # o modelo não respondeu (erro, timeout, resposta ilegível)
    def self.apply(flag:, llm_output:)
      new(flag).apply(llm_output)
    end

    def initialize(flag)
      @flag = flag
      @expected_type = TYPE_FOR_FLAG.fetch(flag)
      @range = TrainingLoadRules::RANGES.fetch(flag)
    end

    def apply(llm_output)
      return fallback(LLM_UNAVAILABLE, divergent: false) if llm_output.nil?

      return fallback(INVALID_OUTPUT, divergent: true) unless llm_output.is_a?(Hash)

      llm_type = llm_output["adjustment_type"]
      llm_percentage = numeric(llm_output["adjustment_percentage"])

      unless VALID_TYPES.include?(llm_type) && llm_percentage
        return fallback(INVALID_OUTPUT, divergent: true, llm_type: llm_type,
                        llm_percentage: llm_output["adjustment_percentage"])
      end

      if llm_type != @expected_type
        return fallback(TYPE_OVERRIDDEN, divergent: true, llm_type: llm_type,
                        llm_percentage: llm_percentage)
      end

      magnitude = llm_percentage.abs
      clamped = magnitude.clamp(@range.min, @range.max)
      clamped = clamped.to_i if clamped == clamped.to_i

      Decision.new(
        adjustment_type: @expected_type,
        percentage: clamped,
        divergent: clamped != magnitude,
        reason: clamped == magnitude ? COMPLIANT : PERCENTAGE_CLAMPED,
        llm_type: llm_type,
        llm_percentage: llm_percentage
      )
    end

    private

    def fallback(reason, divergent:, llm_type: nil, llm_percentage: nil)
      Decision.new(
        adjustment_type: @expected_type,
        percentage: FALLBACK_PERCENTAGE.fetch(@flag),
        divergent: divergent,
        reason: reason,
        llm_type: llm_type,
        llm_percentage: llm_percentage
      )
    end

    def numeric(value)
      return value.to_f if value.is_a?(Numeric) && value.to_f.finite?
      return Float(value) if value.is_a?(String) && value.strip.match?(/\A-?\d+(\.\d+)?\z/)

      nil
    rescue ArgumentError
      nil
    end
  end
end
