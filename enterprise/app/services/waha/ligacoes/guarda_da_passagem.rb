# Onde a passagem da ligação (#3512) mora: `call.meta['passagem']`, sempre mudada sob a trava da linha do `Call`. Usado
# por Waha::Ligacoes::Passagem e Waha::Ligacoes::Resgate, que esperam `@call`.
module Waha::Ligacoes::GuardaDaPassagem
  CHAVE = 'passagem'.freeze

  private

  def nova(de_quem:, para:, modo:, rodada: nil, de_nome: nil)
    { 'id' => SecureRandom.hex(6), 'de' => de_quem&.id, 'de_nome' => de_nome || de_quem&.available_name, 'para' => para,
      'modo' => modo, 'fase' => 'tocando', 'rodada' => rodada, 'desde' => Time.zone.now.to_i }
  end

  # Troca a passagem sob a trava, só nas `fases` dadas (e só a passagem `id`, quando dado); devolve a nova.
  def mudar!(fases:, id: nil)
    @call.with_lock do
      atual = @call.meta.to_h[CHAVE]
      raise Waha::Ligacoes::Passagem::Mudou, 'passagem changed' unless @call.in_progress? && atual && fases.include?(atual['fase'])
      raise Waha::Ligacoes::Passagem::Mudou, 'another passagem' unless id.nil? || atual['id'] == id

      gravar!(yield(atual))
    end
  end

  def gravar!(passagem)
    @call.update!(meta: (@call.meta || {}).merge(CHAVE => passagem))
    passagem
  end

  # Tira a passagem `id` (se ainda for ela e não estiver no meio da troca, salvo quando a troca falhou) e a devolve.
  def tirar!(id, trocando: false)
    @call.with_lock do
      atual = @call.meta.to_h[CHAVE]
      next nil unless atual && atual['id'] == id && (trocando || atual['fase'] != 'trocando')

      @call.update!(meta: @call.meta.except(CHAVE))
      atual
    end
  end

  # O tempo da fase atual (Waha::Ligacoes::PassagemJob).
  def agendar(passagem, tempo)
    Waha::Ligacoes::PassagemJob.set(wait: tempo).perform_later(@call.id, passagem['id'], passagem['fase'])
  end

  def aviso
    @aviso ||= Waha::Ligacoes::AvisoDaPassagem.new(@call)
  end

  def destinatarios(passagem)
    [*passagem['para'], passagem['aceito_por']].compact.uniq
  end
end
