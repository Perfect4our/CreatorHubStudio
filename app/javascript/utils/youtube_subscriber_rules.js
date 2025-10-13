// YouTube Subscriber Count Rounding Rules and Validation
// This utility provides validation for YouTube's public subscriber count display format
//
// YouTube rounds subscriber counts as follows:
// - 0-999: Exact count
// - 1,000-9,999: Rounded to nearest 10 (e.g., 1,126 → 1.12K → valid range: 1,120-1,129)
// - 10,000-99,999: Rounded to nearest 100 (e.g., 12,345 → 12.3K → valid range: 12,300-12,399)
// - 100,000-999,999: Rounded to nearest 1,000 (e.g., 123,456 → 123K → valid range: 123,000-123,999)
// - 1,000,000+: Rounded to nearest 10,000 (e.g., 1,234,567 → 1.23M → valid range: 1,230,000-1,239,999)

export function getSubscriberRoundingRules(count) {
  const numCount = parseInt(count, 10)
  
  if (isNaN(numCount) || numCount < 0) {
    return {
      precision: 1,
      minValid: 0,
      maxValid: 0,
      displayFormat: '0',
      roundedValue: 0,
      isValid: false
    }
  }
  
  let precision, rounded, displayFormat
  
  if (numCount < 1000) {
    // 0-999: Exact count
    precision = 1
    rounded = numCount
    displayFormat = numCount.toLocaleString()
  } else if (numCount < 10000) {
    // 1,000-9,999: Round to nearest 10
    precision = 10
    rounded = Math.floor(numCount / 10) * 10
    displayFormat = (rounded / 1000).toFixed(2) + 'K'
  } else if (numCount < 100000) {
    // 10,000-99,999: Round to nearest 100
    precision = 100
    rounded = Math.floor(numCount / 100) * 100
    displayFormat = (rounded / 1000).toFixed(1) + 'K'
  } else if (numCount < 1000000) {
    // 100,000-999,999: Round to nearest 1,000
    precision = 1000
    rounded = Math.floor(numCount / 1000) * 1000
    displayFormat = (rounded / 1000) + 'K'
  } else {
    // 1,000,000+: Round to nearest 10,000
    precision = 10000
    rounded = Math.floor(numCount / 10000) * 10000
    displayFormat = (rounded / 1000000).toFixed(2) + 'M'
  }
  
  return {
    precision: precision,
    minValid: rounded,
    maxValid: rounded + precision - 1,
    displayFormat: displayFormat,
    roundedValue: rounded,
    isValid: true
  }
}

// Validate if a subscriber count is within the valid range for its rounded value
export function validateSubscriberCount(currentCount, newCount) {
  const currentRules = getSubscriberRoundingRules(currentCount)
  const newRules = getSubscriberRoundingRules(newCount)
  
  // Check if new count is within the same rounding bucket as current
  const sameRoundedValue = currentRules.roundedValue === newRules.roundedValue
  
  if (!sameRoundedValue) {
    return {
      valid: false,
      message: `New count must be between ${currentRules.minValid.toLocaleString()} and ${currentRules.maxValid.toLocaleString()} (YouTube displays as ${currentRules.displayFormat})`,
      minValid: currentRules.minValid,
      maxValid: currentRules.maxValid,
      displayFormat: currentRules.displayFormat
    }
  }
  
  return {
    valid: true,
    message: 'Valid subscriber count',
    minValid: currentRules.minValid,
    maxValid: currentRules.maxValid,
    displayFormat: currentRules.displayFormat
  }
}

// Format subscriber count for display
export function formatSubscriberCount(count) {
  const rules = getSubscriberRoundingRules(count)
  return rules.displayFormat
}

// Get valid range message for display
export function getValidRangeMessage(count) {
  const rules = getSubscriberRoundingRules(count)
  if (!rules.isValid) return 'Invalid count'
  
  if (rules.precision === 1) {
    return `Exact count: ${rules.minValid.toLocaleString()}`
  }
  
  return `Valid range: ${rules.minValid.toLocaleString()} - ${rules.maxValid.toLocaleString()} (displays as ${rules.displayFormat})`
}

