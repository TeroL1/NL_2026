def restore_fraction(coefficients, index = 0, trace = false)
  if index == coefficients.length - 1
    numerator, denominator = coefficients[index], 1
  else
    # a + 1/(p/q) = (a*p + q)/p.
    tail_numerator, tail_denominator = restore_fraction(coefficients, index + 1, trace)
    numerator = coefficients[index] * tail_numerator + tail_denominator
    denominator = tail_numerator
  end

  puts "Шаг #{index + 1}: #{numerator}/#{denominator}" if trace
  [numerator, denominator]
end

def main(arguments)
  if arguments == ['--help']
    puts 'Запуск: ruby continued_fraction.rb [--trace] a0 a1 ... an'
    puts 'Первый коэффициент целый; остальные положительные целые. Не более 128 коэффициентов.'
    return
  end

  arguments = arguments.dup
  trace = !!arguments.delete('--trace')
  raise ArgumentError, 'Передайте хотя бы один коэффициент.' if arguments.empty?
  raise ArgumentError, 'Допускается не более 128 коэффициентов.' if arguments.length > 128

  coefficients = arguments.map do |token|
    unless token.match?(/\A[+-]?\d{1,100}\z/)
      raise ArgumentError, "Коэффициент должен быть целым числом (до 100 цифр): #{token}"
    end
    Integer(token, 10)
  end
  unless coefficients.drop(1).all? { |value| value.positive? }
    raise ArgumentError, 'Все коэффициенты, кроме первого, должны быть больше нуля.'
  end

  puts "Коэффициенты: #{coefficients.inspect}"
  numerator, denominator = restore_fraction(coefficients, 0, trace)
  divisor = numerator.gcd(denominator)
  puts "Результат: #{numerator / divisor}/#{denominator / divisor}"
end

if __FILE__ == $PROGRAM_NAME
  begin
    main(ARGV)
  rescue ArgumentError => error
    warn "Ошибка: #{error.message}"
    exit 2
  end
end
