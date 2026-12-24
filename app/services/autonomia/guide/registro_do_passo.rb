# O que um passo do Guia cria por um cliente já está gravado (#4083)? O processo pode cair entre gravar e anotar o fim: aí é
# o banco que responde, e a pessoa lê que foi feito, em vez de ter que conferir. A mensagem ao cliente, que só sai com o toque
# da pessoa, tem a dela (`ConferenciaDaAcao`).
#
# O passo recebe o número do registro na mesma transação que grava o registro: ou ficam os dois, ou nenhum. Assim o Guia nunca
# toma como dele o que alguém criou à mão. Passo sem número não quer dizer que nada foi feito: fica na dúvida, sem repetir.
class Autonomia::Guide::RegistroDoPasso
  # A ação -> o registro que, gravado, diz que ela foi feita.
  CRIA = { 'POST crm/follow_ups' => 'Crm::FollowUp', 'POST contacts/:contact_id/notes' => 'Note' }.freeze
  NUMERO = 'criado'.freeze

  # O caderno (`Diario`) chama daqui de dentro da gravação do registro.
  def self.nasceu(execucao, indice, registro)
    passo = execucao.passos[indice]
    return if passo.nil? || CRIA[passo['acao']] != registro.class.name

    # rubocop:disable Rails/SkipsModelValidations
    ::Autonomia::Guide::Execucao.where(id: execucao.id)
                                .update_all(['passos = jsonb_set(passos, ARRAY[?, ?], to_jsonb(?::bigint))', indice.to_s, NUMERO, registro.id])
    # rubocop:enable Rails/SkipsModelValidations
  end

  # Dá como feitos os passos sem desfecho cujo registro está no banco, com o desfazer deles. -> se fechou algum.
  def self.fechar!(execucao)
    return false if execucao.nil? || execucao.desfeita? || execucao.passos.none? { |passo| passo['ok'].nil? }

    new(execucao.reload).fechar!
  end

  def initialize(execucao)
    @execucao = execucao
  end

  def fechar!
    @execucao.passos.each_with_index.count do |passo, indice|
      registro = CRIA[passo['acao']].constantize.find_by(id: passo[NUMERO]) if passo['ok'].nil? && passo[NUMERO]
      registro && concluir(indice, registro)
    end.positive?
  rescue ActiveRecord::ActiveRecordError => e
    # Sem conseguir conferir, o passo segue na dúvida.
    Rails.logger.warn("[autonomia][guide][registro_do_passo] execucao=#{@execucao.id} #{e.class}")
    @execucao.reload
    false
  end

  private

  def concluir(indice, registro)
    @execucao.transaction do
      anotar(indice, registro) unless @execucao.mudancas.exists?(record_type: registro.class.name, record_id: registro.id)
      @execucao.terminar_passo(indice, feito: true, registro: registro.id)
    end
    true
  end

  # A queda levou o caderno do passo. O que nasceu volta para ele: sem isto, o desfazer deixaria o retorno marcado.
  def anotar(indice, registro)
    caderno = ::Autonomia::Guide::Diario::Sessao.new
    [registro.try(:series), registro].compact.each do |criado|
      caderno.anotar(::Autonomia::Guide::Diario::Entrada.new(
                       objeto: criado, tabela: criado.class.table_name, record_type: criado.class.name, record_id: criado.id,
                       operacao: 'create', antes: {}, depois: ::Autonomia::Guide::Diario.linha(criado)
                     ))
    end
    # O estado de antes da conversa adiada se perdeu com o caderno: a pessoa lê que essa parte não volta.
    caderno.nao_volta(::Conversation.table_name) if registro.try(:snooze_conversation?)
    ::Autonomia::Guide::Diario.persistir(@execucao, indice, caderno)
    # A queda pode ter vindo antes de o card saber do retorno.
    ::Crm::FollowUps::CardNextDueUpdater.update(registro.card, validar: false) if registro.respond_to?(:card)
  end
end
