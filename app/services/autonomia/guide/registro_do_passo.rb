# O que um passo do Guia cria por um cliente já está gravado (#4083)? O processo pode cair entre gravar e anotar: aí é o
# banco que responde, e a pessoa lê que foi feito, em vez de ter que conferir. A mensagem ao cliente, que só sai com o toque
# da pessoa, tem a dela (`ConferenciaDaAcao`).
#
# Só vale o que se reconhece com certeza: quem gravou foi quem pediu, no mesmo cliente, com o mesmo texto, depois de o passo
# começar. Não achar não quer dizer que não foi feito: fica na dúvida, e o Guia não repete.
class Autonomia::Guide::RegistroDoPasso
  # A ação -> onde ela grava, quem fica como autor, o texto que a identifica e o cliente dela, do mais certo para o menos.
  CRIA = {
    'POST crm/follow_ups' => { lista: :crm_follow_ups, autor: :created_by_id, texto: 'title', cliente: %w[card_id contact_id] },
    'POST contacts/:contact_id/notes' => { lista: :notes, autor: :user_id, texto: 'content', cliente: %w[contact_id] }
  }.freeze

  # Guardada no passo antes de ele rodar: do texto, só o resumo, como em `AndamentoAnterior.marca`.
  def self.prova(acao, dados)
    return unless CRIA.key?(acao.to_s)

    texto = ::Autonomia::Guide::Formatos::Conferencia.new(acao, dados[:corpo]).valores[CRIA[acao.to_s][:texto]]
    { 'desde' => Time.current.iso8601(6), 'texto' => resumo(texto) } if texto.present?
  end

  def self.resumo(texto) = Digest::SHA256.hexdigest(texto.to_s)

  # Dá como feitos os passos sem desfecho cujo registro está no banco, com o desfazer deles. -> se fechou algum.
  def self.fechar!(execucao) = execucao.present? && !execucao.desfeita? && new(execucao).fechar!

  def initialize(execucao)
    @execucao = execucao
  end

  def fechar!
    @execucao.passos.each_with_index.count do |passo, indice|
      registro = gravado(passo) if passo['ok'].nil? && passo['prova'].present?
      registro && concluir(indice, registro)
    end.positive?
  rescue ActiveRecord::ActiveRecordError => e
    # Sem conseguir conferir, o passo segue na dúvida.
    Rails.logger.warn("[autonomia][guide][registro_do_passo] execucao=#{@execucao.id} #{e.class}")
    @execucao.reload
    false
  end

  private

  def gravado(passo)
    cria = CRIA.fetch(passo['acao'])
    campo = cria[:cliente].find { |nome| passo['alvo'].to_h[nome].present? }
    return if campo.nil?

    da_pessoa(passo, cria).where(campo => passo['alvo'][campo])
                          .find { |registro| self.class.resumo(registro[cria[:texto]]) == passo['prova']['texto'] }
  end

  def da_pessoa(passo, cria)
    @execucao.account.public_send(cria[:lista])
             .where(cria[:autor] => @execucao.user_id).where(created_at: Time.zone.parse(passo['prova']['desde'])..)
             .where.not(id: de_outros_passos(passo['acao'])).order(:id)
  end

  # Dois retornos iguais pedidos de propósito são dois registros.
  def de_outros_passos(acao) = @execucao.passos.select { |passo| passo['acao'] == acao }.pluck('registro').compact

  def concluir(indice, registro)
    @execucao.transaction do
      anotar(indice, [registro.try(:series), registro].compact)
      @execucao.terminar_passo(indice, feito: true, registro: registro.id)
    end
    true
  end

  # O que nasceu entra no caderno, se a queda não deixou: sem isto, o desfazer deixaria o retorno marcado.
  def anotar(indice, criados)
    caderno = ::Autonomia::Guide::Diario::Sessao.new
    criados.each do |criado|
      next if @execucao.mudancas.exists?(record_type: criado.class.name, record_id: criado.id)

      caderno.anotar(::Autonomia::Guide::Diario::Entrada.new(
                       objeto: criado, tabela: criado.class.table_name, record_type: criado.class.name, record_id: criado.id,
                       operacao: 'create', antes: {}, depois: ::Autonomia::Guide::Diario.linha(criado)
                     ))
    end
    ::Autonomia::Guide::Diario.persistir(@execucao, indice, caderno)
  end
end
