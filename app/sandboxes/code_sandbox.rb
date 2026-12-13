class CodeSandbox < MXC::Sandbox
  MEMORY_LIMIT_WHERE_THE_KERNEL_TAKES_ONE = RUBY_PLATFORM.include?("linux") ? { memory: 1.gigabyte } : {}

  timeout 90
  limits cpu_time: 60, **MEMORY_LIMIT_WHERE_THE_KERNEL_TAKES_ONE
  priority :low
  env "MPLBACKEND" => "Agg"
end
