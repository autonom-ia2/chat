# A mensagem que o lote acordou (#936, #4085): mudar o registro pode disparar uma automação que fala com o cliente, e
# isso a pessoa precisa saber.
#
# Só conta a que saiu para quem o lote mexeu e que ninguém pediu: resposta do robô a quem acabou de escrever, nota
# interna e mensagem de gente da equipe são o dia a dia da conta, e não param uma tarefa de centenas de registros.
class Autonomia::Guide::Tarefas::MensagensDoLote
  # A resposta do robô sai logo depois da mensagem do cliente; consultas demoradas levam alguns minutos.
  SEM_PERGUNTA_ANTES = <<~SQL.squish.freeze
    NOT EXISTS (
      SELECT 1 FROM messages recebidas
      WHERE recebidas.conversation_id = messages.conversation_id
        AND recebidas.message_type = #{::Message.message_types[:incoming]}
        AND recebidas.created_at BETWEEN messages.created_at - INTERVAL '10 minutes' AND messages.created_at
    )
  SQL

  def initialize(execucao)
    @execucao = execucao
  end

  def saiu?(desde, ate)
    escopo = ::Message.where(account_id: @execucao.account_id, created_at: desde..ate, message_type: %i[outgoing template], private: false)
                      .where('sender_type IS NULL OR sender_type <> ?', 'User').where(SEM_PERGUNTA_ANTES)
    # O que mudou não aponta para ninguém (uma configuração, por exemplo): aí conta qualquer uma da conta.
    escopo = escopo.where(conversation_id: conversas) if tocados.values.any?(&:any?)
    escopo.exists?
  end

  private

  def conversas
    da_conta = ::Conversation.where(account_id: @execucao.account_id)
    da_conta.where(id: tocados[:conversas].to_a).or(da_conta.where(contact_id: tocados[:contatos].to_a)).select(:id)
  end

  def tocados
    @tocados ||= @execucao.mudancas.reorder(nil).each_with_object({ conversas: Set.new, contatos: Set.new }) do |mudanca, ids|
      tipo, id = alvo(mudanca)
      case tipo
      when 'Conversation' then ids[:conversas] << id
      when 'Contact' then ids[:contatos] << id
      else ligados(tipo, id, ids)
      end
    end
  end

  # A etiqueta posta ou tirada mora numa linha própria, que diz de quem é.
  def alvo(mudanca)
    dados = mudanca.antes.to_h.merge(mudanca.depois.to_h)
    return [dados['taggable_type'], dados['taggable_id']] if dados['taggable_type'].present?

    [mudanca.record_type, mudanca.record_id]
  end

  # O card, o lembrete, a nota: de quem são está nas colunas do registro.
  def ligados(tipo, id, ids)
    classe = tipo.safe_constantize
    colunas = classe ? { 'conversation_id' => :conversas, 'contact_id' => :contatos }.slice(*classe.column_names) : {}
    return if colunas.empty?

    registro = classe.unscoped.find_by(classe.primary_key => id)
    colunas.each { |coluna, grupo| ids[grupo] << registro[coluna] if registro&.[](coluna) }
  end
end
