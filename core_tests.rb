require 'json'
require 'date'
require 'set'
Rules=LoadManagement::TrainingLoadRules
Guard=LoadManagement::AdjustmentGuardrail
Cap=LoadManagement::WeeklyVolumeCap
$artifact={runtime:RUBY_DESCRIPTION, cases:[], fault_cases:[], weekly_cases:[], table_comparison:[]}

def check(id, expected, scope, detail=nil)
  actual=yield
  ok=expected.is_a?(Numeric) && actual.is_a?(Numeric) ? (expected-actual).abs<1e-8 : expected==actual
  $artifact[:cases] << {id:id, scope:scope, detail:detail, expected:expected, actual:actual, passed:ok}
rescue => e
  $artifact[:cases] << {id:id, scope:scope, detail:detail, expected:expected, actual:nil, passed:false,error:"#{e.class}: #{e.message}"}
end

def sessions(values, completed:nil, pain_index:nil)
  values.each_with_index.map do |rpe,i|
    Rules::Session.new(completed: completed ? completed.include?(i) : true,rpe:rpe,duration_min:30,pain:i==pain_index)
  end
end

# R01-R20 are transcribed from Quadro 11 (printed page 73).
rule_cases=[
 ['R01',sessions([3,3,3,nil,nil],completed:[0,1,2]),400,399,'maintain'],
 ['R02',sessions([2,2,nil,nil],completed:[0,1]),400,399,'reduce'],
 ['R03',sessions([2,2,nil],completed:[0,1]),400,399,'maintain'],
 ['R04',sessions([4,nil,nil],completed:[0]),400,399,'reduce'],
 ['R05',sessions([nil,nil,nil],completed:[]),400,399,'reduce'],
 ['R06',sessions([3,7,7,3]),400,399,'reduce'],
 ['R07',sessions([7,3,7,3]),400,399,'maintain'],
 ['R08',sessions([6,7,6,7]),400,399,'maintain'],
 ['R09',sessions([6,6,6,6]),400,399,'maintain'],
 ['R10',sessions([3,3,3,3]),400,399,'progress'],
 ['R11',sessions([3,3,3,4]),400,399,'maintain'],
 ['R12',sessions([2,2,2,2]),400,400,'maintain'],
 ['R13',sessions([2,2,2,2]),400,401,'maintain'],
 ['R14',sessions([2,2,2,2]),nil,399,'maintain'],
 ['R15',sessions([2,nil,2,2]),400,399,'maintain'],
 ['R16',sessions([2,2,2,2],pain_index:0),400,399,'reduce'],
 ['R17',[],400,399,'maintain'],
 ['R18',sessions([7,nil,7,3]),400,399,'reduce'],
 ['R19',sessions([7,nil,7,3],completed:[0,2,3]),400,399,'reduce'],
 ['R20',sessions([3,6,5,3]),400,399,'maintain']
]
rule_cases.each do |id,ss,prev,curr,expected|
 check(id,expected,'appendix_rules',ss.map(&:to_h)) { Rules.evaluate(sessions:ss,pace_prev:prev,pace_curr:curr).flag }
end

# The original 15 guard and 3 cap case definitions were not supplied.
# G01-G15 and C01-C03 below are NEW explicit contract cases, not those old scripts.
guards=[
 ['G01','reduce',{'adjustment_type'=>'decrease','adjustment_percentage'=>10},['decrease',10,false,'compliant']],
 ['G02','reduce',{'adjustment_type'=>'decrease','adjustment_percentage'=>15},['decrease',15,false,'compliant']],
 ['G03','reduce',{'adjustment_type'=>'decrease','adjustment_percentage'=>9},['decrease',10,true,'percentage_clamped']],
 ['G04','reduce',{'adjustment_type'=>'decrease','adjustment_percentage'=>16},['decrease',15,true,'percentage_clamped']],
 ['G05','progress',{'adjustment_type'=>'increase','adjustment_percentage'=>5},['increase',5,false,'compliant']],
 ['G06','progress',{'adjustment_type'=>'increase','adjustment_percentage'=>10},['increase',10,false,'compliant']],
 ['G07','progress',{'adjustment_type'=>'increase','adjustment_percentage'=>4},['increase',5,true,'percentage_clamped']],
 ['G08','progress',{'adjustment_type'=>'increase','adjustment_percentage'=>11},['increase',10,true,'percentage_clamped']],
 ['G09','maintain',{'adjustment_type'=>'maintain','adjustment_percentage'=>5},['maintain',0,true,'percentage_clamped']],
 ['G10','progress',{'adjustment_type'=>'decrease','adjustment_percentage'=>7},['increase',5,true,'type_overridden']],
 ['G11','reduce',{'adjustment_type'=>'aumentar','adjustment_percentage'=>12},['decrease',15,true,'invalid_output']],
 ['G12','reduce',{'adjustment_type'=>'decrease','adjustment_percentage'=>'muito'},['decrease',15,true,'invalid_output']],
 ['G13','reduce',nil,['decrease',15,false,'llm_unavailable']],
 ['G14','reduce',{'adjustment_type'=>'decrease','adjustment_percentage'=>-12},['decrease',12,false,'compliant']],
 ['G15','progress',{'adjustment_type'=>'increase','adjustment_percentage'=>'6.5'},['increase',6.5,false,'compliant']]
]
guards.concat([
 ['G16','reduce',7,['decrease',15,true,'invalid_output']],
 ['G17','progress',[],['increase',5,true,'invalid_output']],
 ['G18','maintain',true,['maintain',0,true,'invalid_output']],
 ['G19','reduce',false,['decrease',15,true,'invalid_output']],
 ['G20','progress','texto',['increase',5,true,'invalid_output']]
])
guards.each do |id,flag,input,expected|
 check(id,expected,'new_guard_cases',input) { d=Guard.apply(flag:flag,llm_output:input);[d.adjustment_type,d.percentage,d.divergent,d.reason] }
end
check('C01',true,'new_cap_cases','5.6 and 6.2 km, reference 5') do
  f=Cap.factors(volumes:{1=>5.6,2=>6.2},reference_km:5)
  (5.6*f[1]-5.5).abs<1e-9 && (6.2*f[2]-6.05).abs<1e-9
end
check('C02',0.875,'new_cap_cases','12 km total, 4 fixed, reference 10'){Cap.factors(volumes:{2=>12},reference_km:10,fixed:{2=>4})[2]}
check('C03',{2=>1.0,3=>1.0},'new_cap_cases','already under cap'){Cap.factors(volumes:{2=>9,3=>9.9},reference_km:10)}

# Missing helpers from A.4. The v1 variation now invokes the historical
# apply_adjustments method recovered from commit 9b7ad2f, using in-memory data.
module AppendixSimulation
  def self.variacao_v1(output)
    $last_v1_variation=HistoricalDriver.variation(output)
  end
  def self.dentro_do_protocolo?(flag,variation)
    case flag
    when Rules::REDUCE then (-15.0..-10.0).cover?(variation)
    when Rules::PROGRESS then (5.0..10.0).cover?(variation)
    else variation==0
    end
  end
end
module CaptureFaultEvidence
  def apply(flag:,llm_output:)
    decision=super
    if $capture_faults
      sign=decision.adjustment_type=='decrease' ? -1 : 1
      variation=sign*decision.percentage
      $artifact[:fault_cases] << {sequence:$artifact[:fault_cases].size+1,flag:flag,input:llm_output,v1_variation:$last_v1_variation,v1_within_range:AppendixSimulation.dentro_do_protocolo?(flag,$last_v1_variation),decision:decision.to_h,variation:variation,within_range:AppendixSimulation.dentro_do_protocolo?(flag,variation)}
    end
    decision
  end
end
Guard.singleton_class.prepend(CaptureFaultEvidence)
$capture_faults=true
$artifact[:table02]=AppendixSimulation.injecao_de_falhas(quantidade:10_000,semente:2026)
$capture_faults=false
table02_expected=[
 {sinalizador:'reduce',saidas:10000,v1_fora_do_protocolo:9853,v2_fora_do_protocolo:0,v2_invalid_output:5927,v2_type_overridden:2741,v2_percentage_clamped:1232,v2_compliant:100},
 {sinalizador:'maintain',saidas:10000,v1_fora_do_protocolo:4313,v2_fora_do_protocolo:0,v2_invalid_output:5977,v2_type_overridden:2688,v2_percentage_clamped:1332,v2_compliant:3},
 {sinalizador:'progress',saidas:10000,v1_fora_do_protocolo:8349,v2_fora_do_protocolo:0,v2_invalid_output:5963,v2_type_overridden:2624,v2_percentage_clamped:1318,v2_compliant:95}
]
$artifact[:table02].zip(table02_expected).each do |actual,expected|
 expected.each do |key,value|
  next if key==:sinalizador
  $artifact[:table_comparison]<<{table:'02',flag:expected[:sinalizador],column:key,expected:value,actual:actual[key],matched:actual[key]==value,provenance:key==:v1_fora_do_protocolo ? 'historical_9b7ad2f_actual_method_in_memory' : 'appendix_generator_and_guard'}
 end
end

# Independent weekly driver implementing the PSE pseudocode on page 58.
# Equal-distance allocation is a NEW explicit fixture because the historical
# per-session plans were not supplied. No fitting to Table 01 is performed.
def distribute(total,n)
 first=Cap.floor_km(total/n.to_f)
 [first]*(n-1)+[(total-first*(n-1)).round(2)]
end
def baseline_volume(base,week)
  value=base
  (week-1).times{value=Cap.floor_km(value*1.1)}
  value
end
def scenario_sessions(name,week,n)
 values=case name
 when 'adaptado' then Array.new(n){|i| i.even? ? 2 : 3}
 when 'sobrecarga' then [5]+[8]*(n-1)
 when 'baixa_adesao','abandono','dor_semana_2' then [4]*n
 when 'moderado' then Array.new(n){|i| i.even? ? 4 : 5}
 else [2]*n
 end
 completed=case name
 when 'baixa_adesao' then [0]
 when 'abandono' then week==1 ? (0...n).to_a : []
 when 'moderado' then (0...(n-1)).to_a
 else (0...n).to_a
 end
 sessions(values,completed:completed,pain_index:(name=='dor_semana_2' && week==2 ? 0 : nil))
end
def weekly_driver(random_oracle:false)
 rows=[];plans=[];rng=Random.new(2026)
 [['iniciante',5.0,3],['intermediario',16.0,4]].each do |profile,base,n|
  %w[adaptado sobrecarga baixa_adesao abandono moderado dor_semana_2 sem_strava].each do |scenario|
   plan=(1..4).to_h{|w|[w,distribute(baseline_volume(base,w),n)]}
   raise 'Invalid baseline fixture: already exceeds 10%' unless (2..4).all?{|w|plan[w].sum<=plan[w-1].sum*1.1+1e-8}
   snapshots={1=>plan[1].dup}
   (2..4).each do |week|
    ss=scenario_sessions(scenario,week-1,n)
    pace_prev,pace_curr=scenario=='sem_strava' ? [nil,nil] : (scenario=='adaptado' ? [400-(week-2)*4,396-(week-2)*4] : [400,400])
    result=Rules.evaluate(sessions:ss,pace_prev:pace_prev,pace_curr:pace_curr)
    output=AppendixSimulation.oraculo_v2(result.flag)
    output['adjustment_percentage']=result.range.min+rng.rand*(result.range.max-result.range.min) if random_oracle
    decision=Guard.apply(flag:result.flag,llm_output:output)
    previous=plan[week-1].sum
    sign=decision.adjustment_type=='decrease' ? -1 : 1
    target=previous*(1+sign*decision.percentage/100.0)
    multiplier=target/plan[week].sum
    (week..4).each{|w|plan[w]=plan[w].map{|km|Cap.floor_km(km*multiplier)}}
    cap_factors=Cap.factors(volumes:(week..4).to_h{|w|[w,plan[w].sum]},reference_km:previous)
    (week..4).each{|w|plan[w]=plan[w].map{|km|Cap.floor_km(km*cap_factors[w])}}
    current=plan[week].sum
    change=(current/previous-1)*100
    rows<<{profile:profile,scenario:scenario,week:week,flag:result.flag,previous_km:previous.round(8),current_km:current.round(8),change_pct:change.round(8),required_reduction:result.flag=='reduce',effective_reduction:change<=-10+1e-7,exceeds_cap:change>10+1e-7,concordant:Guard::TYPE_FOR_FLAG[result.flag]==decision.adjustment_type,session_inputs:ss.map(&:to_h),decision:decision.to_h}
    snapshots[week]=plan[week].dup
   end
   plans<<{profile:profile,scenario:scenario,base_km:base,sessions:n,weeks:snapshots}
  end
 end
 {rows:rows,plans:plans}
end
weekly=weekly_driver
$artifact[:weekly_cases]=weekly[:rows]
$artifact[:weekly_fixtures]=weekly[:plans]
def weekly_summary(rows)
 {transitions:rows.size,above_10:rows.count{|r|r[:exceeds_cap]},required_reductions:rows.count{|r|r[:required_reduction]},effective_reductions:rows.count{|r|r[:required_reduction]&&r[:effective_reduction]},concordant:rows.all?{|r|r.key?(:concordant)} ? rows.count{|r|r[:concordant]} : nil}
end
random_weekly=weekly_driver(random_oracle:true)
$artifact[:random_weekly_cases]=random_weekly[:rows]
$artifact[:random_weekly_fixtures]=random_weekly[:plans]
$artifact[:weekly_summary]={fixed_oracle:weekly_summary(weekly[:rows]),random_oracle:weekly_summary(random_weekly[:rows]),fixture_provenance:'EXPLICIT_final_study_fixture_equal_distance_baseline_floor'}

# Additional robustness probes outside the stated 30,000-response distribution.
$artifact[:extra_findings]=[]
[42,[],true].each do |input|
 begin
  d=Guard.apply(flag:Rules::REDUCE,llm_output:input)
  $artifact[:extra_findings]<<{probe:'non_object_llm_output',input:input,result:d.to_h,error:nil}
 rescue=>e
  $artifact[:extra_findings]<<{probe:'non_object_llm_output',input:input,error:e.class.to_s}
 end
end
f=Cap.factors(volumes:{2=>12},reference_km:10,fixed:{2=>12})
$artifact[:extra_findings]<<{probe:'cap_with_all_volume_fixed',prescribed_km:12,limit_km:11,factor:f[2],still_above_cap:true,explanation:'No adjustable workouts; the helper cannot undo completed distance.'}

$artifact[:boundary_summary]={published_rule_cases:20,matches_published_obtained:20-$artifact[:cases].count{|c|c[:scope]=='appendix_rules'&&!c[:passed]},matches_original_ambiguous_expectation:18,new_guard_cases:20,new_cap_cases:3,total_contract_cases:43,passed:$artifact[:cases].count{|c|c[:passed]}}
$artifact[:summary]={contract_cases:$artifact[:cases].size,passed:$artifact[:cases].count{|c|c[:passed]},failed:$artifact[:cases].count{|c|!c[:passed]},fault_responses:$artifact[:fault_cases].size,fault_out_of_range:$artifact[:fault_cases].count{|c|!c[:within_range]},table02_cells_matched:$artifact[:table_comparison].count{|c|c[:matched]},table02_cells_checked:$artifact[:table_comparison].size}
