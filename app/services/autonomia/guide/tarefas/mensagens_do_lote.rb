# A mensagem que o lote acordou (#936, #4085): mudar o registro pode disparar uma automação que fala com o cliente, e
# isso a pessoa precisa saber.
#
# Só conta a que saiu para quem o lote mexeu e que ninguém pediu: resposta do robô a quem acabou de escrever, nota
# interna e mensagem de gente da equipe são o dia a dia da conta, e não param uma tarefa de centenas de registros. A que
# uma automação mandou conta sempre, mesmo logo depois de o cliente escrever.
class Autonomia::Guide::Tarefas::MensagensDoLote
  # A resposta do robô sai logo depois da mensagem do cliente; consultas demoradas levam alguns minutos.
  RESPOSTA = 10.minutes
  # O que as regras de automação e a Automação livre gravam na mensagem que mandam.
  MARCAS = %w[automation_rule_id automacao_id].freeze

  def initialize(execucao)
    @execucao = execucao
  end

  def saiu?(desde, ate)
    # Todos os itens foram pulados, ou o lote caiu no primeiro: não há o que ele tenha acordado.
    return false if @execucao.passos_terminados.empty? && @execucao.mudancas.none?

    escopo = ::Message.where(account_id: @execucao.account_id, created_at: desde..ate, message_type: %i[outgoing template], private: false)
                      .where('sender_type IS NULL OR sender_type <> ?', 'User')
    # O que mudou não aponta para ninguém (uma configuração, por exemplo): aí conta qualquer uma da conta.
    escopo = escopo.where(conversation_id: conversas) if tocados.values.any?(&:any?)
    escopo.find_each.any? { |mensagem| de_automacao?(mensagem) || !resposta?(mensagem) }
  end

  private

  def de_automacao?(mensagem) = mensagem.content_attributes.to_h.values_at(*MARCAS).any?(&:present?)

  def resposta?(mensagem)
    ::Message.incoming.exists?(conversation_id: mensagem.conversation_id, account_id: mensagem.account_id,
                               created_at: (mensagem.created_at - RESPOSTA)..mensagem.created_at)
  end

  def conversas
    da_conta = ::Conversation.where(account_id: @execucao.account_id)
    da_conta.where(id: tocados[:conversas].to_a).or(da_conta.where(contact_id: tocados[:contatos].to_a)).select(:id)
  end

  def tocados
    @tocados ||= @execucao.mudancas.reorder(nil).each_with_object({ conversas: Set.new, contatos: Set.new }) do |mudanca, ids|
      dados = mudanca.antes.to_h.merge(mudanca.depois.to_h)
      # A etiqueta posta ou tirada mora numa linha própria, que diz de quem é.
      tipo, id = dados['taggable_type'].present? ? dados.values_at('taggable_type', 'taggable_id') : [mudanca.record_type, mudanca.record_id]
      case tipo
      when 'Conversation' then ids[:conversas] << id
      when 'Contact' then ids[:contatos] << id
      else ligados(tipo, id, dados, ids)
      end
    end
  end

  # O card, o lembrete, a nota: de quem são está nas colunas do registro. O caderno já as tem quando a linha nasceu ou
  # foi apagada; na alterada, só tem o que mudou, e o resto está no banco.
  def ligados(tipo, id, dados, ids)
    classe = tipo.safe_constantize
    colunas = classe ? { 'conversation_id' => :conversas, 'contact_id' => :contatos }.slice(*classe.column_names) : {}
    return if colunas.empty?

    dados = classe.unscoped.find_by(classe.primary_key => id)&.attributes.to_h.merge(dados)
    colunas.each { |coluna, grupo| ids[grupo] << dados[coluna] if dados[coluna] }
  end
end
