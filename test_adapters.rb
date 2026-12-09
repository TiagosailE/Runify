require 'time'
require 'date'
require 'json'
class Time
 def self.current;Time.utc(2026,11,15,12,0,0);end
end
class Date
 class << self;attr_accessor :test_today;end
 def self.current;test_today||Date.new(2026,11,15);end
end
class SilentLogger
 def info(*);end
 def error(*);end
 def warn(*);end
end
module Rails
 def self.logger;@test_logger||=SilentLogger.new;end
end

# In-memory doubles: these do not exercise ActiveRecord, persistence or locks.
class ApplicationRecord
 attr_accessor :experience_points,:level,:streak
 def self.belongs_to(*);end
 def self.has_many(*);end
 def self.validates(*);end
 def self.before_validation(*);end
 def with_lock;yield;end
 def save;true;end
end
FakeWorkout=Struct.new(:distance,:duration,:week_number,:status,:workout_details,keyword_init:true) do
 def save;true;end
end
class WorkoutScope
 def initialize(workouts);@workouts=workouts;end
 def where(query,week,status)
  raise 'Unexpected query in test double' unless query=='week_number >= ? AND status = ?'
  @workouts.select{|w|w.week_number>=week && w.status==status}
 end
end
FakePlan=Struct.new(:workouts)
module HistoricalDriver
 def self.apply(output,workouts,week)
  instance=HistoricalAdjustmentService.allocate
  instance.instance_variable_set(:@training_plan,FakePlan.new(WorkoutScope.new(workouts)))
  instance.instance_variable_set(:@user,nil)
  response={'candidates'=>[{'content'=>{'parts'=>[{'text'=>JSON.generate(output)}]}}]}
  instance.send(:apply_adjustments,response,week)
 end
 def self.variation(output)
  workout=FakeWorkout.new(distance:100.0,duration:3600,week_number:2,status:'pending',workout_details:{})
  apply(output,[workout],2)
  (workout.distance-100).round(8)
 end
end
