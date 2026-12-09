# Exact private method from repository commit 9b7ad2f2fbaecad473df809b5aa762ed20fe25e8.
# Class name isolated; network methods not loaded or invoked.
class HistoricalAdjustmentService
  def apply_adjustments(gemini_response, current_week)
    content = gemini_response.dig('candidates', 0, 'content', 'parts', 0, 'text')
    return unless content
    
    clean_content = content.gsub(/```json|```/m, '').strip
    adjustment_data = JSON.parse(clean_content)
    
    adjustment_type = adjustment_data['adjustment_type']
    percentage = adjustment_data['adjustment_percentage'].to_f / 100.0
    
    remaining_workouts = @training_plan.workouts.where('week_number >= ? AND status = ?', current_week, 'pending')
    
    adjusted_count = 0
    
    remaining_workouts.each do |workout|
      original_distance = workout.distance
      original_duration = workout.duration
      
      case adjustment_type
      when 'increase'
        workout.distance = (workout.distance * (1 + percentage)).round(2)
        workout.duration = (workout.duration * (1 + percentage)).to_i
      when 'decrease'
        workout.distance = (workout.distance * (1 - percentage.abs)).round(2)
        workout.duration = (workout.duration * (1 - percentage.abs)).to_i
      when 'maintain'
        workout.distance = (workout.distance * 1.05).round(2)
        workout.duration = (workout.duration * 1.05).to_i
      end
      
      workout.distance = [workout.distance, 1.0].max
      workout.duration = [workout.duration, 600].max
      
      workout.workout_details = (workout.workout_details || {}).merge({
        'ai_adjustment' => {
          'adjusted_at' => Time.current.iso8601,
          'type' => adjustment_type,
          'percentage' => (percentage * 100).round(1),
          'reason' => adjustment_data['analysis'],
          'recommendations' => adjustment_data['recommendations'],
          'red_flags' => adjustment_data['red_flags'],
          'original_distance' => original_distance,
          'original_duration' => original_duration
        }
      })
      
      if workout.save
        adjusted_count += 1
      end
    end
    
    Rails.logger.info "=== AI ADJUSTMENT APPLIED ==="
    Rails.logger.info "Type: #{adjustment_type}"
    Rails.logger.info "Percentage: #{(percentage * 100).round(1)}%"
    Rails.logger.info "Workouts adjusted: #{adjusted_count}"
    Rails.logger.info "Analysis: #{adjustment_data['analysis']}"
    Rails.logger.info "Red Flags: #{adjustment_data['red_flags'].join(', ')}" if adjustment_data['red_flags']&.any?
    
    if adjustment_data['red_flags']&.any?
      NotificationService.send_adjustment_alert(@user, adjustment_data)
    end
    
    true
  rescue JSON::ParserError => e
    Rails.logger.error "Erro ao fazer parse do JSON de ajuste: #{e.message}"
    false
  end


end
