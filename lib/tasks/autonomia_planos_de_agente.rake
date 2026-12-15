namespace :autonomia do
  namespace :planos_de_agente do
    # #3719, decisão 4: grava o plano das contas que já usam a Cotação, um contratado ou, desde o #3912, a Prospecção
    # (`PlanosDeAgente::ContasAtuais`).
    # Escrita em banco: em produção, só com o OK do Rodrigo. Sem APLICAR=1 é só a prévia (nada é gravado).
    # Idempotente: rodar de novo não muda o plano que já existe. Nenhuma conta pausa e nenhum aceite é gravado.
    #
    #   bundle exec rails autonomia:planos_de_agente:contas_atuais             # prévia
    #   APLICAR=1 bundle exec rails autonomia:planos_de_agente:contas_atuais   # grava
    desc 'Grava o plano de agente das contas atuais (Cotação ou Prospecção ligada, contratado liberado, grátis ou pausado)'
    task contas_atuais: :environment do
      tarefa = Autonomia::PlanosDeAgente::ContasAtuais.new
      puts "[autonomia][planos_de_agente][previa] #{tarefa.previa.to_json}"
      next puts('[autonomia][planos_de_agente] prévia: nada gravado (APLICAR=1 grava).') if ENV['APLICAR'] != '1'

      puts "[autonomia][planos_de_agente][aplicado] #{tarefa.aplicar!.to_json}"
      puts "[autonomia][planos_de_agente][depois] #{tarefa.previa.to_json}"
    end
  end
end
