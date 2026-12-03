namespace :waha do
  # #3330: conserta o nome dos contatos antigos que ficaram com o código interno do WhatsApp (Waha::NomesAntigos).
  # Sem APPLY=1 é só a prévia: nada é gravado. Uma conta por vez, em lotes; rode de novo para o próximo lote.
  # Runbook: docs/runbooks/waha-nomes-dos-contatos.md
  #   ACCOUNT_ID=1 bundle exec rails waha:nomes_dos_contatos                      prévia
  #   ACCOUNT_ID=1 APPLY=1 bundle exec rails waha:nomes_dos_contatos              grava um lote (LOTE=50, PAUSA=2 segundos)
  #   ACCOUNT_ID=1 DESFAZER=1 bundle exec rails waha:nomes_dos_contatos           prévia do desfazer
  #   ACCOUNT_ID=1 DESFAZER=1 APPLY=1 bundle exec rails waha:nomes_dos_contatos   devolve o nome anterior
  desc 'Troca o código interno do WhatsApp pelo nome nos contatos antigos de uma conta (prévia por padrão)'
  task nomes_dos_contatos: :environment do
    # Nome e telefone de contato não vão ao log: sem argumentos de job, sem SQL e sem linhas de info.
    ActiveJob::Base.log_arguments = false
    [Rails.logger, ActiveRecord::Base.logger].compact.uniq.each { |logger| logger.level = :warn }

    account = Account.find(Integer(ENV.fetch('ACCOUNT_ID'), 10))
    gravar = ENV['APPLY'] == '1'
    desfazer = ENV['DESFAZER'] == '1'
    lote = Integer(ENV.fetch('LOTE', Waha::NomesAntigos::LOTE.to_s), 10)
    pausa = Float(ENV.fetch('PAUSA', Waha::NomesAntigos::PAUSA.to_s))
    nomes = Waha::NomesAntigos.new(account: account, gravar: gravar, lote: lote, pausa: pausa)

    puts "waha:nomes_dos_contatos account=#{account.id} #{desfazer ? 'desfazer' : 'corrigir'} #{gravar ? 'GRAVANDO' : 'PRÉVIA'} lote=#{lote}"
    puts "  contatos na conta: #{(desfazer ? nomes.trocados : nomes.pendentes).count}"

    $stdout.sync = true
    relatar = ->(linha) { puts "  contact=#{linha.contact_id} #{linha.situacao} (#{linha.motivo})" }
    linhas = desfazer ? nomes.desfazer(&relatar) : nomes.corrigir(&relatar)

    resumo = linhas.map { |linha| "#{linha.situacao}:#{linha.motivo}" }.tally.sort.map { |chave, total| "#{chave}=#{total}" }
    puts "  resumo: #{resumo.join(' ').presence || 'nada a fazer'}"
    puts '  nada foi gravado; para gravar, rode de novo com APPLY=1' unless gravar
  end
end
