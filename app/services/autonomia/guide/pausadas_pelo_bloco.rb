# Ajustar um bloco pelo Guia pausa as automações que outra pessoa ligou e que usam esse bloco (Definicao#salvar_versao!).
# O Desfazer religa cada uma, no nome de quem a ligou, quando tudo está como estava antes da pausa (#4085): o bloco voltou
# à versão de antes, ninguém mexeu na automação, e os outros blocos que ela usa são os mesmos. Senão ela rodaria, com os
# direitos de quem a ligou, algo que essa pessoa não viu; aí fica pausada, e o cartão mostra o caminho para ligar.
#
# O desfazer anda de trás para frente e a pausa vem depois do bloco: na vez dela se confere só a própria automação, e a
# decisão espera o bloco voltar.
class Autonomia::Guide::PausadasPeloBloco
  AUTOMACAO = 'Autonomia::Automacao::Definicao'.freeze
  MOTIVO = 'ficou_pausada'.freeze

  # O relatório guarda o momento do desfazer. Quando alguém já ligou a automação, o cartão diz isso e tira o botão.
  def self.atualizar(relatorio)
    ids = Array(relatorio['conflitos']).filter_map { |conflito| conflito['id'] if conflito['motivo'] == MOTIVO }
    return relatorio if ids.empty?

    ligadas = ::Autonomia::Automacao::Definicao.where(id: ids, ativa: true).ids
    conflitos = relatorio['conflitos'].map do |conflito|
      conflito['motivo'] == MOTIVO && ligadas.include?(conflito['id']) ? conflito.merge('ligada' => true) : conflito
    end
    relatorio.merge('conflitos' => conflitos)
  end

  def initialize(mudancas)
    @mudancas = mudancas.select { |mudanca| mudanca.record_type == AUTOMACAO && mudanca.operacao == 'update' }
    @guardadas = []
  end

  # Verdadeiro quando a mudança é uma pausa dessas: quem desfaz a deixa para o `resolver`.
  def guardar?(mudanca)
    bloco = bloco_que_pausou(mudanca)
    automacao = bloco && ::Autonomia::Automacao::Definicao.find_by(id: mudanca.record_id)
    return false if automacao.nil? || automacao.ativa

    @guardadas << [mudanca, bloco, automacao.updated_at == hora(mudanca.depois['updated_at'])]
    true
  end

  # Depois que o resto voltou: entrega cada pausa, e o nome da automação quando ela continua pausada.
  def resolver
    @guardadas.each do |mudanca, bloco, intacta|
      automacao = ::Autonomia::Automacao::Definicao.find(mudanca.record_id)
      religou = intacta && automacao.religar_como_antes!(hora_final(mudanca)) { blocos_como_antes?(automacao, bloco, mudanca) }
      yield mudanca, (automacao.nome unless religou)
    end
  end

  private

  # A ação que salva um bloco muda a versão dele e só o `ativa` das outras automações.
  def bloco_que_pausou(mudanca)
    return unless @mudancas.include?(mudanca) && so_pausou?(mudanca)

    @mudancas.find { |outra| outra.passo == mudanca.passo && outra.record_id != mudanca.record_id && outra.antes.key?('versao_ativa_id') }
  end

  def so_pausou?(mudanca)
    mudanca.antes['ativa'] == true && mudanca.depois['ativa'] == false && !mudanca.antes.key?('versao_ativa_id')
  end

  # O `updated_at` que a automação tem agora se só o desfazer mexeu nela: o da pausa ou, quando o Guia já a tinha mudado
  # antes na mesma execução, o de antes da primeira mudança.
  def hora_final(mudanca)
    primeira = @mudancas.select { |outra| outra.record_id == mudanca.record_id }.min_by(&:ordem)
    hora(primeira == mudanca ? mudanca.depois['updated_at'] : primeira.antes['updated_at'])
  end

  # O bloco ajustado voltou à versão de antes, e os outros não ganharam versão nem voltaram a uma antiga desde a pausa.
  # Vale a hora da própria pausa: a do caderno é um instante depois, e a versão salva nesse meio passaria por antiga.
  def blocos_como_antes?(automacao, bloco, mudanca)
    pausada_em = hora(mudanca.depois['updated_at'])
    ajustado, outros = travados(automacao.blocos_alcancados).partition { |usado| usado.id == bloco.record_id }
    return false if ajustado.any? { |usado| usado.versao_ativa_id != bloco.antes['versao_ativa_id'] }

    outros.all? { |usado| mesma_versao_desde?(usado, pausada_em) } && !desfeitos_depois?(outros.map(&:id), mudanca.created_at, pausada_em)
  end

  # Relidos com a trava: quem salvar um deles agora espera a automação religar, e aí a pausa como sempre.
  def travados(blocos) = ::Autonomia::Automacao::Definicao.where(id: blocos.map(&:id)).order(:id).lock.to_a

  def mesma_versao_desde?(bloco, pausada_em)
    versao = bloco.versao_ativa
    versao.present? && versao.created_at <= pausada_em
  end

  # O ajuste de antes da pausa, desfeito depois dela, devolve o bloco a uma versão que a data não mostra. O ajuste feito
  # depois da pausa e desfeito volta à versão que valia nela: não conta.
  def desfeitos_depois?(ids, anotada_em, pausada_em)
    ::Autonomia::Guide::Mudanca.joins(:execucao).where(record_type: AUTOMACAO, record_id: ids, created_at: ..anotada_em)
                               .exists?(autonomia_guide_executions: { desfeita_em: pausada_em.. })
  end

  # O caderno guarda a hora como o Postgres a escreve, em UTC e sem fuso.
  def hora(texto) = texto && ActiveSupport::TimeZone['UTC'].parse(texto)
end
