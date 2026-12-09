# Run in a separate Ruby process, not inside the Rails console.
require 'json'
require_relative 'test_adapters'
require_relative 'historical_method'
require_relative 'sources/appendix/training_load_rules'
require_relative 'sources/appendix/adjustment_guardrail'
require_relative 'sources/appendix/weekly_volume_cap'
require_relative 'sources/appendix/simulacao_excerpt'
require_relative 'sources/repository/app/services/ai_adjustment_service'
require_relative 'sources/repository/app/services/xp_service'
require_relative 'sources/repository/app/models/squad_member'
require_relative 'sources/repository/app/models/squad'
require_relative 'core_tests'
require_relative 'extended_tests'
require_relative 'xp_daily'
$artifact[:execution]={finished_utc:Time.now.utc.iso8601,runner:'run_native.rb',seed:2026}
puts JSON.generate($artifact)
exit($artifact[:summary][:failed].zero? && $artifact[:summary][:fault_out_of_range].zero? && $artifact[:summary][:table02_cells_matched]==21 ? 0 : 1)

