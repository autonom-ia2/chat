# Kit de demo em tela real (#3557): a demo com o motor WAHA liga só os crons da lista DEMO_CRONS (nomes do
# config/schedule.yml, separados por vírgula), e cada um roda uma vez quando o Sidekiq sobe, para a capacidade do motor
# não esperar o primeiro ciclo de 5 min. Só age em development e com a variável presente. Fora disso (produção, ou
# quem desenvolve sem a variável), a agenda passa inteira e nada muda.
module DemoCrons
  # O carregador do próprio sidekiq-cron relê a agenda inteira no :startup. Apontado para um arquivo que não existe, ele
  # pula (Sidekiq::Cron::ScheduleLoader#has_schedule_file?), e fica valendo só a agenda filtrada.
  SEM_AGENDA = 'config/schedule.demo-sem-agenda.yml'.freeze

  module_function

  def ativo?(env = ENV)
    Rails.env.development? && env['DEMO_CRONS'].present?
  end

  def nomes(env = ENV)
    env['DEMO_CRONS'].to_s.split(',').map(&:strip).compact_blank
  end

  def filtrar(schedule, env = ENV)
    return schedule unless ativo?(env)

    schedule.slice(*nomes(env))
  end

  # As classes dos crons que ficam de fora da demo.
  def classes_fora(schedule, env = ENV)
    schedule.except(*nomes(env)).values.filter_map { |cron| cron['class'] }.to_set
  end

  # O kit de antes deixava o poller enfileirar a agenda inteira em filas que ninguém ouvia. Com o Redis da demo de pé,
  # essas sobras rodariam agora (câmbio, IMAP...): saem antes, pela classe.
  def limpar_sobras(schedule, env = ENV)
    require 'sidekiq/api'
    fora = classes_fora(schedule, env)
    Sidekiq::Queue.all.each { |fila| fila.each { |job| job.delete if fora.include?(job.display_class) } }
  end
end
