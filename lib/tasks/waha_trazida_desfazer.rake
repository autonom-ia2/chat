namespace :waha do
  # #3326: desfaz uma importação do período desconectado (Waha::Trazidas::Desfazer). Sem APPLY=1 é só a prévia: nada é gravado.
  #   TRAZIDA_ID=1 bundle exec rails waha:trazida_desfazer                         prévia
  #   TRAZIDA_ID=1 APPLY=1 bundle exec rails waha:trazida_desfazer                 desfaz
  #   TRAZIDA_ID=1 APPLY=1 SEM_CONECTOR=1 bundle exec rails waha:trazida_desfazer  caixa que saiu do motor: não avisa o conector
  desc 'Desfaz uma importação de conversas do período desconectado (prévia por padrão)'
  task trazida_desfazer: :environment do
    # Nome e telefone de contato não vão ao log: sem argumentos de job, sem SQL e sem linhas de info.
    ActiveJob::Base.log_arguments = false
    [Rails.logger, ActiveRecord::Base.logger].compact.uniq.each { |logger| logger.level = :warn }

    trazida = Waha::Trazida.find(Integer(ENV.fetch('TRAZIDA_ID'), 10))
    puts "waha:trazida_desfazer trazida=#{trazida.id} account=#{trazida.account_id} inbox=#{trazida.inbox_id} " \
         "situacao=#{trazida.situacao} mensagens=#{trazida.trazidas} conversas=#{trazida.conversas_com_mensagens.size}"
    next puts('  nada foi gravado; para desfazer, rode de novo com APPLY=1') unless ENV['APPLY'] == '1'

    contagem = Waha::Trazidas::Desfazer.new(trazida, avisar_conector: ENV['SEM_CONECTOR'] != '1').perform
    puts "  #{contagem.map { |nome, total| "#{nome}=#{total}" }.join(' ').presence || 'nada a desfazer'}"
  end
end
