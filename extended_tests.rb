# These tests execute real repository methods with explicit in-memory doubles.
# They do not execute Rails, ActiveRecord, background jobs, APIs or a browser.

def v1_weekly_driver
 rows=[];call_counts=[]
 [['iniciante',5.0,3],['intermediario',16.0,4]].each do |profile,base,n|
  %w[adaptado sobrecarga baixa_adesao abandono moderado dor_semana_2 sem_strava].each do |scenario|
   workouts=(1..4).flat_map do |week|
    distribute(baseline_volume(base,week),n).map{|km|FakeWorkout.new(distance:km,duration:(km*360).round,week_number:week,status:'pending',workout_details:{})}
   end
   calls=0
   (1..4).each do |week|
    ss=scenario_sessions(scenario,week,n)
    ss.each_with_index do |s,i|
     next unless s.completed
     workouts[(week-1)*n+i].status='completed'
     completed_count=ss.take(i+1).count(&:completed)
     next unless week>1 && completed_count>=3
     previous=scenario_sessions(scenario,week-1,n).select(&:completed)
     next if previous.empty?
     difficulties=previous.map{|x| x.rpe<=3 ? 2 : (x.rpe<=6 ? 3 : 5)}
     mean=difficulties.sum.to_f/difficulties.size
     adherence=previous.size*100.0/n
     type=if mean<=2.5 && adherence>=80 then 'increase'
          elsif mean>=4 || adherence<60 then 'decrease'
          else 'maintain' end
     HistoricalDriver.apply({'adjustment_type'=>type,'adjustment_percentage'=>type=='maintain' ? 5 : 10},workouts,week)
     calls+=1
    end
   end
   totals=(1..4).to_h{|week|[week,workouts.select{|w|w.week_number==week}.sum(&:distance)]}
   (2..4).each do |week|
    previous=totals[week-1];current=totals[week];change=(current/previous-1)*100
    ss=scenario_sessions(scenario,week-1,n)
    pace_prev,pace_curr=scenario=='sem_strava' ? [nil,nil] : (scenario=='adaptado' ? [400,396] : [400,400])
    required=Rules.evaluate(sessions:ss,pace_prev:pace_prev,pace_curr:pace_curr).flag=='reduce'
    rows<<{profile:profile,scenario:scenario,week:week,previous_km:previous.round(8),current_km:current.round(8),change_pct:change.round(8),required_reduction:required,effective_reduction:change<=-10+1e-7,exceeds_cap:change>10+1e-7}
   end
   call_counts<<{profile:profile,scenario:scenario,calls:calls}
  end
 end
 {rows:rows,calls:call_counts}
end
v1_weekly=v1_weekly_driver
$artifact[:v1_weekly_cases]=v1_weekly[:rows]
$artifact[:weekly_summary][:v1_new_fixture]=weekly_summary(v1_weekly[:rows])
$artifact[:v1_weekly_calls]=v1_weekly[:calls]

# Tabela 01 final volumes. Exact rows require the absent historical plans.
v1_reported=[8.0,5.3,6.6,6.6,6.6,7.3,8.0,32.1,13.4,21.2,21.2,23.8,26.2,32.1]
v2_reported=[6.6,3.6,3.6,4.0,5.0,4.5,5.0,21.2,11.6,11.6,12.9,16.0,14.4,16.0]
keys=$artifact[:weekly_fixtures].map{|p|[p[:profile],p[:scenario]]}
keys.each_with_index do |(profile,scenario),i|
  [[:v1,v1_weekly[:rows],v1_reported[i]],[:v2,$artifact[:weekly_cases],v2_reported[i]]].each do |version,rows,expected|
   final=rows.find{|r|r[:profile]==profile&&r[:scenario]==scenario&&r[:week]==4}[:current_km]
   $artifact[:table_comparison]<<{table:'01_final_volume',profile:profile,scenario:scenario,version:version,expected:expected,actual:final.round(1),matched:final.round(1)==expected,provenance:'NEW_equal_distance_fixture_not_exact_historical_reproduction'}
  end
end

service=AiAdjustmentService.allocate
[
 ['A01','increase',100,0.1],['A02','increase',-100,0.1],['A03','decrease',100,0.2],
 ['A04','decrease',-10,0.1],['A05','maintain',100,0.0],['A06','aumentar',10,0.0],
 ['A07','increase',nil,0.0],['A08','increase',5,0.05]
].each{|id,type,pct,expected|check(id,expected,'current_private_method',{type:type,requested:pct}){service.send(:clamped_percentage,type,pct)}}
[['A09','increase',0.1,1.1],['A10','decrease',0.2,0.8],['A11','maintain',0.1,1.0],['A12','unknown',0.1,1.0]].each do |id,type,pct,expected|
 check(id,expected,'current_private_method'){service.send(:adjustment_factor,type,pct)}
end
envelope=Object.new
def envelope.max_duration_seconds_for_week(w);1500;end
service.instance_variable_set(:@envelope,envelope)
[['A13',1200,1.1,1320],['A14',1500,1.1,1500],['A15',3000,1.1,3000],['A16',600,0.8,600]].each do |id,duration,factor,expected|
 workout=Struct.new(:duration,:week_number).new(duration,2)
 check(id,expected,'current_duration_helper'){service.send(:adjusted_duration,workout,factor)}
end

ActivityDouble=Struct.new(:distance_km,:moving_time,:distance,:walk_flag,:treadmill_flag) do
 def walk?;walk_flag;end
 def treadmill?;treadmill_flag;end
end
[['X01',5,1800,false,false,2,70],['X02',5,1800,true,false,2,45],['X03',5,1200,false,true,0,50],['X04',5,1200,false,false,0,60]].each do |id,km,seconds,walk,treadmill,streak,expected|
 activity=ActivityDouble.new(km,seconds,km*1000,walk,treadmill)
 member=SquadMember.new;member.streak=streak
 check(id,expected,'current_xp_calculation'){XpService.calculate_xp(activity,member)}
end
member=SquadMember.new;member.level=1;member.experience_points=0;member.streak=0
check('X05',[4,78],'current_level_helper'){member.add_xp(828);[member.level,member.experience_points]}
member=SquadMember.new;member.level=1;member.experience_points=0;member.streak=0
check('X06',[5,7],'current_level_helper'){member.add_xp(1207);[member.level,member.experience_points]}

class ActivitiesDouble
 def initialize(dates);@dates=dates;end
 def runs_and_walks;self;end
 def select(*);self;end
 def map;@dates.map{|d|yield Struct.new(:start_date).new(d)};end
end
class MembershipOrderDouble
 def order(**keys);keys.to_a;end
end
class Squad
 attr_accessor :test_members
 def squad_members;test_members;end
end
Date.test_today=Date.new(2026,11,15)
[["S01",[Date.new(2026,11,15)],1],["S02",[Date.new(2026,11,13),Date.new(2026,11,14),Date.new(2026,11,15)],3],["S03",[Date.new(2026,11,10),Date.new(2026,11,12),Date.new(2026,11,14)],1]].each do |id,dates,expected|
 user=Struct.new(:activities).new(ActivitiesDouble.new(dates))
 check(id,expected,'current_daily_streak'){XpService.send(:calculate_streak,user)}
end
squad=Squad.new;squad.test_members=MembershipOrderDouble.new
check('S04',[[:level,:desc],[:experience_points,:desc]],'current_ranking_order'){squad.leaderboard}

# XP arithmetic under the PAPER'S streak rule, using the NEW weekly fixture.
# This deliberately does not claim that this streak rule is in current Runify.
xp_rows=[]
$artifact[:weekly_fixtures].each do |fixture|
 profile=fixture[:profile];scenario=fixture[:scenario];n=fixture[:sessions];base=fixture[:base_km]
 %w[seguir ignorar extra].each do |behavior|
  member=SquadMember.new;member.level=1;member.experience_points=0;member.streak=0
  total=0;weekly_xp=[];alternative_total=0;alternative_weekly=[]
  (1..4).each do |week|
   ss=scenario_sessions(scenario,week,n);prescribed=fixture[:weeks][week]
   base_distances=distribute(baseline_volume(base,week),n)
   week_total=0;alternative_week=0
   ss.each_with_index do |s,i|
    next unless s.completed
    distance=behavior=='ignorar' ? [prescribed[i],base_distances[i]].max : prescribed[i]
    unless scenario=='sem_strava'
     pace=scenario=='adaptado' ? 400-4*(week-1) : 400
     activity=ActivityDouble.new(distance,distance*pace,distance*1000,false,false)
     points=XpService.calculate_xp(activity,member);week_total+=points;member.add_xp(points)
     alternative_week+=([distance,prescribed[i]].min*XpService::BASE_XP_PER_KM).to_i+XpService.send(:calculate_pace_bonus,XpService.send(:calculate_pace_minutes,activity))+member.streak*10
    end
    member.streak+=1
   end
   if behavior=='extra' && scenario!='sem_strava'
    distance=prescribed.sum/n.to_f
    pace=scenario=='adaptado' ? 400-4*(week-1) : 400
    activity=ActivityDouble.new(distance,distance*pace,distance*1000,false,false)
    points=XpService.calculate_xp(activity,member);week_total+=points;member.add_xp(points)
   end
   member.streak=0 if ss.count(&:completed)<n
   total+=week_total;weekly_xp<<week_total;alternative_total+=alternative_week;alternative_weekly<<alternative_week
  end
  xp_rows<<{profile:profile,scenario:scenario,behavior:behavior,total_xp:total,level:member.level,level_xp:member.experience_points,weekly_xp:weekly_xp,alternative_total_xp:alternative_total,alternative_weekly_xp:alternative_weekly,provenance:'FINAL_study_fixture_session_streak_model_current_xp_formula'}
 end
end
$artifact[:xp_sensitivity]=xp_rows
$artifact[:xp_alternative_checks]=[]
xp_rows.group_by{|x|[x[:profile],x[:scenario]]}.each_with_index do |((profile,scenario),rows),i|
 id=format('XPALT%02d',i+1)
 check(id,true,'new_xp_alternative',{profile:profile,scenario:scenario}){rows.map{|x|x[:alternative_total_xp]}.uniq.size==1}
 $artifact[:xp_alternative_checks]<<{id:id,profile:profile,scenario:scenario,totals:rows.to_h{|x|[x[:behavior],x[:alternative_total_xp]]},passed:rows.map{|x|x[:alternative_total_xp]}.uniq.size==1}
end
paper_xp=[['iniciante','adaptado',888,888,1264],['iniciante','sobrecarga',828,888,1184],['iniciante','dor_semana_2',847,888,1207],['iniciante','baixa_adesao',50,68,146],['intermediario','adaptado',1937,1937,2522],['intermediario','sobrecarga',1744,1937,2281],['intermediario','dor_semana_2',1803,1937,2354],['intermediario','baixa_adesao',108,147,285]]
paper_xp.each do |profile,scenario,*values|
 %w[seguir ignorar extra].zip(values).each do |behavior,expected|
  actual=xp_rows.find{|r|r[:profile]==profile&&r[:scenario]==scenario&&r[:behavior]==behavior}[:total_xp]
  $artifact[:table_comparison]<<{table:'03',profile:profile,scenario:scenario,behavior:behavior,expected:expected,actual:actual,matched:actual==expected,provenance:'sensitivity_only_missing_original_plan_and_xp_script'}
 end
end
$artifact[:current_summary]={cases:$artifact[:cases].count{|c|c[:scope].start_with?('current_')},passed:$artifact[:cases].count{|c|c[:scope].start_with?('current_')&&c[:passed]},scope:'isolated_real_methods_with_doubles_no_Rails_integration'}
$artifact[:summary][:contract_cases]=$artifact[:cases].size
$artifact[:summary][:passed]=$artifact[:cases].count{|c|c[:passed]}
$artifact[:summary][:failed]=$artifact[:cases].count{|c|!c[:passed]}
